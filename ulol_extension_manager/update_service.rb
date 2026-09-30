# frozen_string_literal: true
# encoding: UTF-8

require 'json'
require 'open-uri'
require 'tmpdir'
require 'fileutils'
require 'time'
require_relative 'zip_archive'

module ULOL
  module ExtensionManager
    module UpdateService
      module_function

      MANAGER_EXTENSION_ID = 'ulol_extension_manager'.freeze
      MANIFEST_URL = 'https://ulolskpproject.github.io/ULOL-Extension-Repository/manifest.json'.freeze
      MANAGED_FOLDER_NAME = 'SeoulSpaceTools'.freeze
      METADATA_FILENAME = '.seoul_space_extension.json'.freeze
      PREFERENCE_KEY = 'SeoulSpace_ExtensionManager'.freeze
      HIDDEN_EXTENSION_IDS = [
        MANAGER_EXTENSION_ID,
        'ulol_tray'
      ].freeze
      DEFAULT_CATEGORY = 'Etc'.freeze
      CATEGORY_BY_EXTENSION_ID = {
        'indoor3d' => 'SeoulSpace',
        'rm_helper' => 'SeoulSpace',
        'seoul_space_verify' => 'SeoulSpace',
        'tag_helper' => 'SeoulSpace',
        'better_ruby_console' => 'Dev'
      }.freeze

      @load_states = {}
      @initialized = false
      @initializing = false
      @migration_restart_required = false

      def manager_remote
        manifest_extensions.find { |ext| ext['id'] == MANAGER_EXTENSION_ID }
      end

      def manager_update_status(current_version)
        remote = manager_remote
        return nil unless remote

        remote_version = remote['version']

        {
          'id' => MANAGER_EXTENSION_ID,
          'name' => remote['name'],
          'current_version' => current_version,
          'latest_version' => remote_version,
          'update_available' => Gem::Version.new(remote_version) > Gem::Version.new(current_version)
        }
      end

      def fetch_manifest
        json_text = URI.open(MANIFEST_URL).read
        JSON.parse(json_text)
      end

      def manifest_extensions
        manifest = fetch_manifest
        extensions = manifest.fetch('extensions', [])

        raise 'manifest.extensions must be an Array' unless extensions.is_a?(Array)

        extensions
      end

      def visible_extensions
        manifest_extensions.select do |ext|
          !HIDDEN_EXTENSION_IDS.include?(ext['id']) &&
            ext.fetch('visibility', 'visible') != 'hidden'
        end
      end

      def plugins_dir
        path = ::Sketchup.find_support_file('Plugins')
        raise 'SketchUp Plugins folder not found' if path.to_s.empty?

        File.expand_path(path)
      end

      def managed_root
        File.join(plugins_dir, MANAGED_FOLDER_NAME)
      end

      def installed_extensions
        ::Sketchup.extensions.map do |ext|
          {
            name: ext.name,
            version: ext.version,
            loaded: ext.loaded?,
            extension_path: ext.extension_path
          }
        end
      end

      def build_status
        visible_extensions.map do |remote|
          metadata = installed_metadata(remote['id'])
          registered = registered_extension(remote['name'], managed: !metadata.nil?)
          legacy = metadata.nil? && registered

          local_version = metadata&.[]('version') || (legacy && registered.version)
          remote_version = remote['version']

          status =
            if metadata.nil? && !legacy
              'not_installed'
            elsif local_version.to_s.empty?
              'update_available'
            elsif Gem::Version.new(remote_version) > Gem::Version.new(local_version)
              'update_available'
            elsif legacy
              'migration_available'
            else
              'up_to_date'
            end

          remote.merge(
            'local_version' => local_version,
            'status' => status,
            'installed' => !metadata.nil? || !!legacy,
            'install_location' => metadata ? 'managed' : (legacy ? 'legacy' : nil),
            'load_state' => runtime_state(remote, registered, metadata),
            'autoload' => startup_enabled?(remote['id'], registered, metadata),
            'visibility' => remote.fetch('visibility', 'visible'),
            'distribution' => remote.fetch('distribution', 'active'),
            'category' => extension_category(remote)
          )
        end
      end

      def extension_category(remote)
        category = remote['category'].to_s.strip
        return category unless category.empty?

        CATEGORY_BY_EXTENSION_ID.fetch(remote['id'], DEFAULT_CATEGORY)
      end

      def find_remote_extension(extension_id)
        remote = manifest_extensions.find { |ext| ext['id'] == extension_id }
        raise "Extension not found: #{extension_id}" unless remote

        remote
      end

      def install_extension(extension_id)
        remote = find_remote_extension(extension_id)
        download_url = remote['download_url']
        raise "download_url missing: #{extension_id}" if download_url.to_s.empty?

        filename = File.basename(URI.parse(download_url).path)
        raise "Invalid download_url: #{download_url}" if filename.to_s.empty?

        temp_dir = Dir.mktmpdir('seoul_space_extension_')
        temp_rbz = File.join(temp_dir, filename)
        download_file(download_url, temp_rbz)

        if extension_id == MANAGER_EXTENSION_ID
          return install_manager_archive(remote, temp_rbz)
        end

        install_managed_archive(remote, temp_rbz)
      ensure
        FileUtils.rm_rf(temp_dir) if temp_dir && Dir.exist?(temp_dir)
      end

      def uninstall_extension(extension_id)
        remote = find_remote_extension(extension_id)
        raise 'The Extension Manager cannot uninstall itself' if extension_id == MANAGER_EXTENSION_ID

        deleted = []
        install_dir = extension_install_dir(extension_id)

        if Dir.exist?(install_dir)
          FileUtils.rm_rf(install_dir)
          raise "Unable to delete extension directory: #{install_dir}" if Dir.exist?(install_dir)
          deleted << install_dir
        end

        deleted.concat(remove_legacy_install(remote))
        set_autoload(extension_id, false)
        @load_states.delete(extension_id)
        deleted
      end

      def set_autoload(extension_id, enabled)
        ::Sketchup.write_default(
          PREFERENCE_KEY,
          autoload_preference_name(extension_id),
          enabled == true || enabled.to_s == 'true'
        )
      end

      def autoload_enabled?(extension_id)
        value = autoload_preference(extension_id)
        value == true || value.to_s == 'true'
      end

      def migration_restart_required?
        @migration_restart_required == true
      end

      def autoload_installed_extensions
        installed_metadata_records.each do |metadata|
          next unless autoload_enabled?(metadata['id'])
          next if @load_states[metadata['id']] == 'restart_required'

          begin
            load_installed_extension(metadata)
          rescue StandardError, ScriptError => e
            @load_states[metadata['id']] = 'error'
            warn "[SeoulSpace-Extension-Manager] Auto-load failed for #{metadata['id']}: #{e.class}: #{e.message}"
          end
        end
      end

      def initialize_managed_extensions
        return true if @initialized || @initializing

        @initializing = true

        begin
          migration_restart_required = false
          cleanup_restart_required = false

          begin
            migration_restart_required = migrate_legacy_installs(visible_extensions)
          rescue StandardError, ScriptError => e
            warn "[SeoulSpace-Extension-Manager] Legacy migration check failed: #{e.class}: #{e.message}"
          end

          begin
            cleanup_restart_required = cleanup_pending_legacy_sources
          rescue StandardError, ScriptError => e
            warn "[SeoulSpace-Extension-Manager] Legacy cleanup failed: #{e.class}: #{e.message}"
          end

          @migration_restart_required = migration_restart_required || cleanup_restart_required
          autoload_installed_extensions
          true
        ensure
          @initialized = true
          @initializing = false
        end
      end

      def load_extension(extension_id)
        metadata = installed_metadata(extension_id)
        raise "Extension is not installed in #{MANAGED_FOLDER_NAME}: #{extension_id}" unless metadata

        load_installed_extension(metadata)
      end

      def reload_extension(extension_id)
        metadata = installed_metadata(extension_id)
        raise "Extension is not installed in #{MANAGED_FOLDER_NAME}: #{extension_id}" unless metadata

        registered = registered_extension(metadata['name'], managed: true)
        unless registered && registered.loaded? && managed_registered_extension?(registered)
          return load_installed_extension(metadata)
        end

        entry_path = resolve_ruby_file(registered.extension_path)
        raise "Loaded extension entry not found: #{registered.extension_path}" unless entry_path
        unless File.extname(entry_path).downcase == '.rb'
          raise 'Encrypted extensions cannot be reloaded; restart SketchUp instead.'
        end

        reload_files(entry_path).each { |path| Kernel.load(path) }
        @load_states[extension_id] = 'loaded'
        true
      rescue StandardError, ScriptError
        @load_states[extension_id] = 'error'
        raise
      end

      def any_update_available?(current_manager_version)
        manager_status = manager_update_status(current_manager_version)
        manager_has_update = manager_status && manager_status['update_available']
        extension_has_update = build_status.any? { |row| row['status'] == 'update_available' }

        manager_has_update || extension_has_update
      end

      def download_file(url, destination)
        URI.open(url) do |source|
          File.open(destination, 'wb') { |target| IO.copy_stream(source, target) }
        end
      end
      private_class_method :download_file

      def migrate_legacy_installs(remotes)
        restart_required = false

        remotes.each do |remote|
          begin
            result = migrate_legacy_install(remote)
            restart_required = true if result == :restart_required
          rescue StandardError, ScriptError => e
            warn "[SeoulSpace-Extension-Manager] Migration failed for #{remote['id']}: #{e.class}: #{e.message}"
          end
        end

        restart_required
      end
      private_class_method :migrate_legacy_installs

      def migrate_legacy_install(remote)
        extension_id = validated_extension_id(remote['id'])
        return false if installed_metadata(extension_id)

        loader = validated_relative_path(remote['loader'], 'loader', single_component: true)
        source_dir = validated_relative_path(remote['source_dir'], 'source_dir', single_component: true)
        if source_dir.casecmp?(MANAGED_FOLDER_NAME)
          raise ArgumentError, "source_dir cannot be #{MANAGED_FOLDER_NAME}"
        end

        legacy_loader = File.join(plugins_dir, loader)
        legacy_source = File.join(plugins_dir, source_dir)
        return false unless File.file?(legacy_loader) && Dir.exist?(legacy_source)

        registered = registered_extension(remote['name'], managed: false)
        was_loaded = !!(registered && registered.loaded?)

        root = managed_root
        FileUtils.mkdir_p(root)
        install_dir = extension_install_dir(extension_id)
        if File.exist?(install_dir)
          raise "Migration target already exists without valid metadata: #{install_dir}"
        end

        stage_dir = Dir.mktmpdir(".#{extension_id}-migration-", root)
        installed = false
        moved_loader = false
        moved_source = false

        begin
          FileUtils.mv(legacy_loader, File.join(stage_dir, loader))
          moved_loader = true
          FileUtils.mv(legacy_source, File.join(stage_dir, source_dir))
          moved_source = true

          local_version =
            if registered && !registered.version.to_s.empty?
              registered.version
            else
              remote['version']
            end

          write_metadata(stage_dir, remote, version: local_version)

          FileUtils.mv(stage_dir, install_dir)
          stage_dir = nil
          installed = true

          if registered
            autoload = if registered.respond_to?(:load_on_start?)
                         registered.load_on_start?
                       else
                         registered.loaded?
                       end
            set_autoload(extension_id, autoload)
          else
            ensure_autoload_default(extension_id)
          end

          if was_loaded
            @load_states[extension_id] = 'restart_required'
            :restart_required
          else
            @load_states[extension_id] = 'unloaded'
            :migrated
          end
        rescue StandardError, ScriptError
          rollback_root = installed ? install_dir : stage_dir

          if rollback_root && Dir.exist?(rollback_root)
            migrated_loader = File.join(rollback_root, loader)
            migrated_source = File.join(rollback_root, source_dir)

            if moved_loader && File.file?(migrated_loader) && !File.exist?(legacy_loader)
              FileUtils.mv(migrated_loader, legacy_loader)
            end
            if moved_source && Dir.exist?(migrated_source) && !File.exist?(legacy_source)
              FileUtils.mv(migrated_source, legacy_source)
            end
          end

          FileUtils.rm_rf(install_dir) if installed && Dir.exist?(install_dir)
          raise
        ensure
          FileUtils.rm_rf(stage_dir) if stage_dir && Dir.exist?(stage_dir)
        end
      end
      private_class_method :migrate_legacy_install

      def install_managed_archive(remote, archive_path)
        extension_id = validated_extension_id(remote['id'])
        root = managed_root
        FileUtils.mkdir_p(root)
        stage_dir = Dir.mktmpdir(".#{extension_id}-", root)
        install_dir = extension_install_dir(extension_id)
        backup_dir = File.join(root, ".#{extension_id}-backup-#{Process.pid}")
        legacy = legacy_install?(remote)
        previous_state = @load_states[extension_id]
        new_install_placed = false
        success = false

        begin
          ZipArchive.extract(archive_path, stage_dir)
          validate_extracted_package!(stage_dir, remote)
          write_metadata(stage_dir, remote)

          FileUtils.rm_rf(backup_dir) if Dir.exist?(backup_dir)
          FileUtils.mv(install_dir, backup_dir) if Dir.exist?(install_dir)
          FileUtils.mv(stage_dir, install_dir)
          stage_dir = nil
          new_install_placed = true

          remove_legacy_install(remote)
          ensure_autoload_default(extension_id)

          if legacy
            @load_states[extension_id] = 'restart_required'
          else
            @load_states[extension_id] = previous_state || 'unloaded'
          end

          success = true
          true
        rescue StandardError, ScriptError
          FileUtils.rm_rf(install_dir) if new_install_placed && Dir.exist?(install_dir)
          FileUtils.mv(backup_dir, install_dir) if Dir.exist?(backup_dir) && !Dir.exist?(install_dir)
          raise
        ensure
          FileUtils.rm_rf(stage_dir) if stage_dir && Dir.exist?(stage_dir)
          FileUtils.rm_rf(backup_dir) if success && Dir.exist?(backup_dir)
        end
      end
      private_class_method :install_managed_archive

      def install_manager_archive(remote, archive_path)
        root = plugins_dir
        loader = validated_relative_path(remote['loader'], 'loader', single_component: true)
        source_dir = validated_relative_path(remote['source_dir'], 'source_dir', single_component: true)
        if source_dir.casecmp?(MANAGED_FOLDER_NAME)
          raise ArgumentError, "source_dir cannot be #{MANAGED_FOLDER_NAME}"
        end

        stage_dir = Dir.mktmpdir('.seoul-space-manager-', root)
        backup_dir = Dir.mktmpdir('.seoul-space-manager-backup-', root)
        target_loader = File.join(root, loader)
        target_source = File.join(root, source_dir)
        backup_loader = File.join(backup_dir, loader)
        backup_source = File.join(backup_dir, source_dir)
        installed_targets = []
        success = false

        begin
          ZipArchive.extract(archive_path, stage_dir)
          validate_extracted_package!(stage_dir, remote)

          FileUtils.mv(target_loader, backup_loader) if File.exist?(target_loader)
          FileUtils.mv(target_source, backup_source) if Dir.exist?(target_source)

          FileUtils.mv(File.join(stage_dir, loader), target_loader)
          installed_targets << target_loader
          FileUtils.mv(File.join(stage_dir, source_dir), target_source)
          installed_targets << target_source
          success = true
          true
        rescue StandardError, ScriptError
          installed_targets.reverse_each do |path|
            File.directory?(path) ? FileUtils.rm_rf(path) : File.delete(path) if File.exist?(path)
          end
          FileUtils.mv(backup_loader, target_loader) if File.exist?(backup_loader)
          FileUtils.mv(backup_source, target_source) if Dir.exist?(backup_source)
          raise
        ensure
          FileUtils.rm_rf(stage_dir) if Dir.exist?(stage_dir)
          if Dir.exist?(backup_dir) && (success || Dir.empty?(backup_dir))
            FileUtils.rm_rf(backup_dir)
          end
        end
      end
      private_class_method :install_manager_archive

      def validate_extracted_package!(stage_dir, remote)
        loader = validated_relative_path(remote['loader'], 'loader')
        source_dir = validated_relative_path(remote['source_dir'], 'source_dir')
        loader_path = File.join(stage_dir, loader)
        source_path = File.join(stage_dir, source_dir)

        raise "RBZ loader missing: #{loader}" unless File.file?(loader_path)
        raise "RBZ source directory missing: #{source_dir}" unless Dir.exist?(source_path)
      end
      private_class_method :validate_extracted_package!

      def write_metadata(stage_dir, remote, version: remote['version'], legacy_cleanup_pending: false)
        metadata = {
          'id' => remote['id'],
          'name' => remote['name'],
          'version' => version,
          'loader' => remote['loader'],
          'source_dir' => remote['source_dir'],
          'installed_at' => Time.now.utc.iso8601
        }
        metadata['legacy_cleanup_pending'] = true if legacy_cleanup_pending
        save_metadata(stage_dir, metadata)
      end
      private_class_method :write_metadata

      def save_metadata(install_dir, metadata)
        path = File.join(install_dir, METADATA_FILENAME)
        File.write(path, JSON.pretty_generate(metadata), encoding: 'UTF-8')
      end
      private_class_method :save_metadata

      def installed_metadata(extension_id)
        path = File.join(extension_install_dir(extension_id), METADATA_FILENAME)
        return nil unless File.file?(path)

        metadata = JSON.parse(File.read(path, encoding: 'UTF-8'))
        return nil unless metadata['id'] == extension_id

        loader = validated_relative_path(metadata['loader'], 'loader')
        source_dir = validated_relative_path(metadata['source_dir'], 'source_dir')
        install_dir = extension_install_dir(extension_id)
        return nil unless File.file?(File.join(install_dir, loader))
        return nil unless Dir.exist?(File.join(install_dir, source_dir))

        metadata
      rescue JSON::ParserError, ArgumentError => e
        warn "[SeoulSpace-Extension-Manager] Invalid installation metadata for #{extension_id}: #{e.message}"
        nil
      end

      def installed_metadata_records
        root = managed_root
        return [] unless Dir.exist?(root)

        Dir.children(root).filter_map do |entry|
          next if entry.start_with?('.')

          installed_metadata(entry)
        end
      end
      private_class_method :installed_metadata_records

      def cleanup_pending_legacy_sources
        restart_required = false

        installed_metadata_records.each do |metadata|
          result = cleanup_pending_legacy_source(metadata)
          restart_required = true if result == :restart_required
        end

        restart_required
      end
      private_class_method :cleanup_pending_legacy_sources

      def cleanup_pending_legacy_source(metadata)
        return false unless metadata && metadata['legacy_cleanup_pending']

        legacy = registered_extension(metadata['name'], managed: false)
        was_loaded = !!(legacy && legacy.loaded?)

        loader = validated_relative_path(metadata['loader'], 'loader', single_component: true)
        source_dir = validated_relative_path(metadata['source_dir'], 'source_dir', single_component: true)
        legacy_loader = File.join(plugins_dir, loader)
        legacy_source = File.join(plugins_dir, source_dir)

        File.delete(legacy_loader) if File.file?(legacy_loader)

        if Dir.exist?(legacy_source)
          FileUtils.rm_rf(legacy_source)
          raise "Unable to delete migrated extension directory: #{legacy_source}" if Dir.exist?(legacy_source)
        end

        metadata = metadata.dup
        metadata.delete('legacy_cleanup_pending')
        save_metadata(extension_install_dir(metadata['id']), metadata)

        if was_loaded
          @load_states[metadata['id']] = 'restart_required'
          :restart_required
        else
          true
        end
      end
      private_class_method :cleanup_pending_legacy_source

      def load_installed_extension(metadata)
        extension_id = metadata['id']
        loader = validated_relative_path(metadata['loader'], 'loader')
        loader_path = File.join(extension_install_dir(extension_id), loader)
        raise "Extension loader not found: #{loader_path}" unless File.file?(loader_path)

        Kernel.load(loader_path)
        registered = registered_extension(metadata['name'], managed: true)
        raise "Extension did not register itself: #{metadata['name']}" unless registered

        registered.check unless registered.loaded?
        raise "Extension did not load: #{metadata['name']}" unless registered.loaded?

        @load_states[extension_id] = 'loaded'
        true
      rescue StandardError, ScriptError
        @load_states[extension_id] = 'error'
        raise
      end
      private_class_method :load_installed_extension

      def reload_files(entry_path)
        directory = File.dirname(entry_path)
        dependencies = []

        File.foreach(entry_path, encoding: 'UTF-8') do |line|
          match = line.match(/^\s*require_relative\s+['"](.+?)['"]/)
          next unless match

          dependency = resolve_ruby_file(File.expand_path(match[1], directory))
          dependencies << dependency if dependency && !dependencies.include?(dependency)
        end

        dependencies << entry_path
      end
      private_class_method :reload_files

      def resolve_ruby_file(path)
        candidates = File.extname(path).empty? ? %w[.rb .rbe .rbs].map { |ext| "#{path}#{ext}" } : [path]
        candidates.find { |candidate| File.file?(candidate) }
      end
      private_class_method :resolve_ruby_file

      def runtime_state(remote, registered, metadata)
        explicit = @load_states[remote['id']]
        return explicit if explicit

        unless metadata
          return registered&.loaded? ? 'loaded' : 'unloaded'
        end

        if registered && registered.loaded? && managed_registered_extension?(registered)
          'loaded'
        else
          'unloaded'
        end
      end
      private_class_method :runtime_state

      def startup_enabled?(extension_id, registered, metadata)
        return autoload_enabled?(extension_id) if metadata
        return false unless registered

        registered.respond_to?(:load_on_start?) && registered.load_on_start?
      end
      private_class_method :startup_enabled?

      def registered_extension(name, managed: nil)
        matches = ::Sketchup.extensions.select { |ext| ext.name == name }
        return matches.first if managed.nil?

        matches.find { |ext| managed_registered_extension?(ext) == managed }
      end
      private_class_method :registered_extension

      def managed_registered_extension?(extension)
        path = File.expand_path(extension.extension_path.to_s)
        root = File.expand_path(managed_root)
        normalized_path = path.tr('\\', '/').downcase
        normalized_root = root.tr('\\', '/').downcase.sub(%r{/+\z}, '')
        normalized_path.start_with?("#{normalized_root}/")
      rescue StandardError
        false
      end
      private_class_method :managed_registered_extension?

      def path_within?(path, directory)
        normalized_path = File.expand_path(path.to_s).tr('\\', '/').downcase
        normalized_directory = File.expand_path(directory).tr('\\', '/').downcase.sub(%r{/+\z}, '')
        normalized_path.start_with?("#{normalized_directory}/")
      rescue StandardError
        false
      end
      private_class_method :path_within?

      def legacy_install?(remote)
        !registered_extension(remote['name'], managed: false).nil?
      end
      private_class_method :legacy_install?

      def remove_legacy_install(remote)
        deleted = []
        loader = validated_relative_path(remote['loader'], 'loader', single_component: true)
        source_dir = validated_relative_path(remote['source_dir'], 'source_dir', single_component: true)
        if source_dir.casecmp?(MANAGED_FOLDER_NAME)
          raise ArgumentError, "source_dir cannot be #{MANAGED_FOLDER_NAME}"
        end
        paths = [File.join(plugins_dir, loader), File.join(plugins_dir, source_dir)]

        paths.each do |path|
          next unless File.exist?(path)

          if File.directory?(path)
            FileUtils.rm_rf(path)
            raise "Unable to delete legacy extension directory: #{path}" if Dir.exist?(path)
          else
            File.delete(path)
          end
          deleted << path
        end

        deleted
      end
      private_class_method :remove_legacy_install

      def extension_install_dir(extension_id)
        File.join(managed_root, validated_extension_id(extension_id))
      end
      private_class_method :extension_install_dir

      def validated_extension_id(extension_id)
        value = extension_id.to_s
        unless value.match?(/\A[A-Za-z0-9][A-Za-z0-9._-]*\z/) && value != '.' && value != '..'
          raise ArgumentError, "Invalid extension id: #{extension_id}"
        end

        value
      end
      private_class_method :validated_extension_id

      def validated_relative_path(value, field, single_component: false)
        path = value.to_s.tr('\\', '/')
        parts = path.split('/')
        invalid = path.empty? || path.start_with?('/') || path.match?(/\A[A-Za-z]:/) ||
                  parts.any? { |part| part.empty? || part == '.' || part == '..' }
        invalid ||= single_component && parts.length != 1
        raise ArgumentError, "Invalid #{field}: #{value}" if invalid

        File.join(*parts)
      end
      private_class_method :validated_relative_path

      def autoload_preference_name(extension_id)
        "autoload_#{validated_extension_id(extension_id)}"
      end
      private_class_method :autoload_preference_name

      def autoload_preference(extension_id)
        ::Sketchup.read_default(
          PREFERENCE_KEY,
          autoload_preference_name(extension_id),
          nil
        )
      end
      private_class_method :autoload_preference

      def ensure_autoload_default(extension_id)
        return unless autoload_preference(extension_id).nil?

        set_autoload(extension_id, true)
      end
      private_class_method :ensure_autoload_default
    end
  end
end
