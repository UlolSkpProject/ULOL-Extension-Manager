# frozen_string_literal: true
# encoding: UTF-8

require 'json'
require 'open-uri'
require 'tmpdir'
require 'fileutils'
require 'time'
require 'digest'
require_relative 'zip_archive'

module ULOL
  module ExtensionManager
    module UpdateService
      module_function

      set_constant = lambda do |name, value|
        remove_const(name) if const_defined?(name, false)
        const_set(name, value)
      end

      set_constant.call(:MANAGER_EXTENSION_ID, 'ulol_extension_manager'.freeze)
      set_constant.call(
        :RAW_REPOSITORY_URL,
        'https://raw.githubusercontent.com/UlolSkpProject/ULOL-Extension-Repository/refs/heads/main'.freeze
      )
      set_constant.call(:MANIFEST_URL, "#{RAW_REPOSITORY_URL}/manifest.json".freeze)
      set_constant.call(:MANAGED_FOLDER_NAME, 'SeoulSpaceTools'.freeze)
      set_constant.call(:METADATA_FILENAME, '.seoul_space_extension.json'.freeze)
      set_constant.call(:MANIFEST_CACHE_FILENAME, '.seoul_space_manifest.json'.freeze)
      set_constant.call(:PACKAGE_METADATA_FILENAME, 'seoul_space_package.json'.freeze)
      set_constant.call(:PACKAGE_SCHEMA_VERSION, 1)
      set_constant.call(:MAX_PACKAGE_METADATA_SIZE, 64 * 1024)
      set_constant.call(:MANIFEST_OPEN_TIMEOUT, 3)
      set_constant.call(:MANIFEST_READ_TIMEOUT, 5)
      set_constant.call(:PREFERENCE_KEY, 'SeoulSpace_ExtensionManager'.freeze)
      set_constant.call(:OFFLINE_FOLDER_PREFERENCE, 'offline_package_folder'.freeze)
      set_constant.call(:CATALOG_MODE_PREFERENCE, 'catalog_mode'.freeze)
      set_constant.call(
        :HIDDEN_EXTENSION_IDS,
        [
          MANAGER_EXTENSION_ID,
          'ulol_tray'
        ].freeze
      )
      set_constant.call(:DEFAULT_CATEGORY, 'Etc'.freeze)
      set_constant.call(
        :CATEGORY_BY_EXTENSION_ID,
        {
          'indoor3d' => 'SeoulSpace',
          'rm_helper' => 'SeoulSpace',
          'seoul_space_verify' => 'SeoulSpace',
          'tag_helper' => 'SeoulSpace',
          'better_ruby_console' => 'Dev'
        }.freeze
      )

      @load_states = {}
      @initialized = false
      @initializing = false
      @migration_restart_required = false

      def manager_remote(remotes = nil)
        (remotes || manifest_extensions).find { |ext| ext['id'] == MANAGER_EXTENSION_ID }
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
        json_text = URI.open(
          MANIFEST_URL,
          open_timeout: MANIFEST_OPEN_TIMEOUT,
          read_timeout: MANIFEST_READ_TIMEOUT
        ).read
        manifest = JSON.parse(json_text)
        manifest_extensions_from(manifest)
        write_manifest_cache(json_text)
        manifest
      end

      def manifest_extensions
        manifest_extensions_from(fetch_manifest)
      rescue StandardError, ScriptError => remote_error
        cached = read_manifest_cache
        if cached
          warn "[SeoulSpace-Extension-Manager] Remote manifest unavailable; using cache: " \
               "#{remote_error.class}: #{remote_error.message}"
          return manifest_extensions_from(cached)
        end

        raise
      end

      def try_manifest_extensions
        manifest_extensions
      rescue StandardError, ScriptError => e
        warn "[SeoulSpace-Extension-Manager] Remote manifest unavailable: #{e.class}: #{e.message}"
        nil
      end

      def runtime_ruby_abi
        RUBY_VERSION.to_s.split('.').first(2).join('.')
      end

      def runtime_platform
        platform = RUBY_PLATFORM.to_s.downcase
        return 'win64' if platform.match?(/mswin|mingw/) && platform.match?(/x64|x86_64/)

        platform
      end

      def resolve_remote_artifact(remote, strict: true)
        artifacts = remote['artifacts']
        return remote unless artifacts
        raise "artifacts must be an Array: #{remote['id']}" unless artifacts.is_a?(Array)

        artifact = artifacts.find do |candidate|
          candidate.is_a?(Hash) &&
            candidate['ruby_abi'].to_s == runtime_ruby_abi &&
            candidate['platform'].to_s == runtime_platform
        end

        if artifact.nil?
          raise "No compatible artifact for #{remote['id']} " \
                "(Ruby #{runtime_ruby_abi}, #{runtime_platform})" if strict
          return nil
        end

        download_url = artifact['download_url'].to_s
        raise "download_url missing for artifact #{artifact['id']}" if download_url.empty?

        remote.merge(
          'download_url' => download_url,
          'artifact_id' => artifact['id'],
          'ruby_abi' => artifact['ruby_abi'],
          'platform' => artifact['platform'],
          'sha256' => artifact['sha256']
        )
      end

      def manifest_extensions_from(manifest)
        raise 'manifest must be an Object' unless manifest.is_a?(Hash)

        extensions = manifest.fetch('extensions', [])
        raise 'manifest.extensions must be an Array' unless extensions.is_a?(Array)

        extensions.map do |extension|
          raise 'manifest extension must be an Object' unless extension.is_a?(Hash)

          artifacts = extension['artifacts']
          if artifacts
            raise "artifacts must be an Array: #{extension['id']}" unless artifacts.is_a?(Array)

            extension
          else
            extension.merge('download_url' => package_download_url(extension))
          end
        end
      end
      private_class_method :manifest_extensions_from

      def manifest_cache_path
        File.join(managed_root, MANIFEST_CACHE_FILENAME)
      end
      private_class_method :manifest_cache_path

      def write_manifest_cache(json_text)
        root = managed_root
        FileUtils.mkdir_p(root)
        path = manifest_cache_path
        temp_path = "#{path}.tmp-#{Process.pid}"
        File.write(temp_path, json_text, encoding: 'UTF-8')
        FileUtils.mv(temp_path, path, force: true)
      ensure
        File.delete(temp_path) if temp_path && File.file?(temp_path)
      end
      private_class_method :write_manifest_cache

      def read_manifest_cache
        path = manifest_cache_path
        return nil unless File.file?(path)

        manifest = JSON.parse(File.read(path, encoding: 'UTF-8'))
        manifest_extensions_from(manifest)
        manifest
      rescue JSON::ParserError, ArgumentError, RuntimeError => e
        warn "[SeoulSpace-Extension-Manager] Invalid manifest cache: #{e.message}"
        nil
      end
      private_class_method :read_manifest_cache

      def visible_extensions(remotes = nil)
        (remotes || manifest_extensions).select do |ext|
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

      def manager_self_update_supported?(remote = nil)
        source_dir =
          if remote
            validated_relative_path(remote['source_dir'], 'source_dir', single_component: true)
          else
            File.basename(__dir__)
          end

        current_source = File.expand_path(__dir__)
        expected_source = File.expand_path(File.join(plugins_dir, source_dir))

        normalize_path(current_source) == normalize_path(expected_source)
      rescue StandardError, ScriptError
        false
      end

      def ensure_manager_install_metadata(current_version, remote = nil)
        return nil unless manager_self_update_supported?(remote)

        metadata = manager_metadata
        return metadata if metadata && metadata['version'].to_s == current_version.to_s

        source_dir = File.basename(__dir__)
        metadata = {
          'id' => MANAGER_EXTENSION_ID,
          'name' => ULOL::ExtensionManager::EXTENSION_NAME,
          'version' => current_version.to_s,
          'loader' => "#{source_dir}.rb",
          'source_dir' => source_dir,
          'installed_at' => Time.now.utc.iso8601
        }
        save_metadata(__dir__, metadata)
        metadata
      rescue StandardError => e
        warn "[SeoulSpace-Extension-Manager] Unable to persist manager metadata: #{e.class}: #{e.message}"
        nil
      end

      def auto_update_manager_if_needed(current_version, remotes)
        remote = manager_remote(remotes)
        return false unless remote
        return false unless manager_self_update_supported?(remote)

        metadata = ensure_manager_install_metadata(current_version, remote)
        return false unless same_version_auto_update_available?(remote, metadata)

        install_extension(MANAGER_EXTENSION_ID, remote: remote)
        true
      rescue StandardError, ScriptError => e
        warn "[SeoulSpace-Extension-Manager] Manager auto-update failed: #{e.class}: #{e.message}"
        false
      end

      def build_status(remotes = nil)
        (remotes || visible_extensions).map do |remote|
          resolved_remote = resolve_remote_artifact(remote, strict: false)
          compatible = !resolved_remote.nil? && declared_runtime_compatible?(resolved_remote)
          metadata = installed_metadata(remote['id'])
          registered = registered_extension(remote['name'], managed: !metadata.nil?)
          legacy = metadata.nil? && registered

          local_version = metadata&.[]('version') || (legacy && registered.version)
          remote_version = remote['version']

          status =
            if !compatible
              'incompatible'
            elsif metadata.nil? && !legacy
              'not_installed'
            elsif metadata && artifact_mismatch?(metadata, resolved_remote)
              'update_available'
            elsif local_version.to_s.empty?
              'update_available'
            elsif Gem::Version.new(remote_version) > Gem::Version.new(local_version)
              'update_available'
            else
              'up_to_date'
            end

          remote.merge(
            'local_version' => local_version,
            'status' => status,
            'compatible' => compatible,
            'runtime_ruby_abi' => runtime_ruby_abi,
            'runtime_platform' => runtime_platform,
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

      def build_offline_status
        catalog = {}

        offline_packages.each do |package|
          catalog[package['id']] = package
        end

        installed_metadata_records.each do |metadata|
          next if HIDDEN_EXTENSION_IDS.include?(metadata['id'])
          next if catalog.key?(metadata['id'])

          catalog[metadata['id']] = metadata.merge(
            'source' => 'installed',
            'description' => metadata.fetch('description', ''),
            'distribution' => metadata.fetch('distribution', 'active'),
            'visibility' => 'visible'
          )
        end

        build_status(catalog.values)
      end

      def catalog_mode
        value = ::Sketchup.read_default(PREFERENCE_KEY, CATALOG_MODE_PREFERENCE, 'online').to_s
        %w[online offline].include?(value) ? value : 'online'
      end

      def set_catalog_mode(mode)
        value = mode.to_s
        raise ArgumentError, "Invalid catalog mode: #{mode}" unless %w[online offline].include?(value)

        ::Sketchup.write_default(PREFERENCE_KEY, CATALOG_MODE_PREFERENCE, value)
        value
      end

      def offline_folder
        path = ::Sketchup.read_default(PREFERENCE_KEY, OFFLINE_FOLDER_PREFERENCE, '').to_s.strip
        return nil if path.empty?

        expanded = File.expand_path(path)
        Dir.exist?(expanded) ? expanded : nil
      end

      def set_offline_folder(path)
        expanded = File.expand_path(path.to_s)
        raise ArgumentError, "Offline package folder not found: #{path}" unless Dir.exist?(expanded)

        ::Sketchup.write_default(PREFERENCE_KEY, OFFLINE_FOLDER_PREFERENCE, expanded)
        expanded
      end

      def scan_offline_packages(folder = offline_folder)
        return [[], []] unless folder

        expanded = File.expand_path(folder)
        raise ArgumentError, "Offline package folder not found: #{folder}" unless Dir.exist?(expanded)

        packages = []
        errors = []

        Dir.children(expanded).sort.each do |entry|
          next unless entry.match?(/\.rbz\z/i)

          archive_path = File.join(expanded, entry)
          next unless File.file?(archive_path)

          begin
            package = read_offline_package(archive_path)
            packages << package
          rescue StandardError, ScriptError => e
            errors << "#{entry}: #{e.message}"
          end
        end

        selected_packages = []
        packages.group_by { |package| package['id'] }.each do |extension_id, matches|
          compatible = matches.select { |package| declared_runtime_compatible?(package) }

          if compatible.length == 1
            selected_packages << compatible.first
          elsif compatible.length > 1
            names = compatible.map { |package| File.basename(package['archive_path']) }
            errors << "Duplicate offline extension id #{extension_id}: #{names.join(', ')}"
          else
            selected_packages << matches.first
          end
        end

        [selected_packages, errors]
      end

      def offline_packages
        packages, errors = scan_offline_packages
        errors.each { |message| warn "[SeoulSpace-Extension-Manager] Offline package ignored: #{message}" }
        packages
      end

      def install_offline_extension(extension_id)
        package = offline_packages.find { |item| item['id'] == extension_id }
        raise "Offline extension not found: #{extension_id}" unless package
        unless declared_runtime_compatible?(package)
          raise "Offline extension is incompatible with Ruby #{runtime_ruby_abi} (#{runtime_platform})"
        end

        install_managed_archive(package, package.fetch('archive_path'))
      end

      def extension_category(remote)
        category = remote['category'].to_s.strip
        return category unless category.empty?

        CATEGORY_BY_EXTENSION_ID.fetch(remote['id'], DEFAULT_CATEGORY)
      end

      def find_remote_extension(extension_id, remotes = nil)
        remote = (remotes || manifest_extensions).find { |ext| ext['id'] == extension_id }
        raise "Extension not found: #{extension_id}" unless remote

        remote
      end

      def install_extension(extension_id, remote: nil)
        remote ||= find_remote_extension(extension_id)
        remote = resolve_remote_artifact(remote)
        download_url = package_download_url(remote)
        filename = package_filename(remote)

        temp_dir = Dir.mktmpdir('seoul_space_extension_')
        temp_rbz = File.join(temp_dir, filename)
        download_file(download_url, temp_rbz)
        verify_download_checksum!(temp_rbz, remote['sha256'])

        if extension_id == MANAGER_EXTENSION_ID
          return install_manager_archive(remote, temp_rbz)
        end

        install_managed_archive(remote, temp_rbz)
      ensure
        FileUtils.rm_rf(temp_dir) if temp_dir && Dir.exist?(temp_dir)
      end

      def uninstall_extension(extension_id)
        raise 'The Extension Manager cannot uninstall itself' if extension_id == MANAGER_EXTENSION_ID

        remote = installed_metadata(extension_id) || find_remote_extension(extension_id)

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

      def autoload_installed_extensions(remotes = nil)
        remote_by_id = Array(remotes).each_with_object({}) do |remote, memo|
          memo[remote['id']] = remote
        end

        installed_metadata_records.each do |metadata|
          next unless autoload_enabled?(metadata['id'])
          next if @load_states[metadata['id']] == 'restart_required'

          begin
            remote = remote_by_id[metadata['id']]
            metadata = auto_update_managed_extension(metadata, remote) if remote
            unless metadata_runtime_compatible?(metadata)
              @load_states[metadata['id']] = 'incompatible'
              next
            end
            load_installed_extension(metadata)
          rescue StandardError, ScriptError => e
            @load_states[metadata['id']] = 'error'
            warn "[SeoulSpace-Extension-Manager] Auto-load failed for #{metadata['id']}: #{e.class}: #{e.message}"
          end
        end
      end

      def initialize_managed_extensions(remotes: :fetch)
        return true if @initialized || @initializing

        @initializing = true

        begin
          resolved_remotes = remotes == :fetch ? try_manifest_extensions : remotes
          visible_remotes = resolved_remotes ? visible_extensions(resolved_remotes) : []
          migration_restart_required = false
          cleanup_restart_required = false

          begin
            migration_restart_required = migrate_legacy_installs(visible_remotes)
          rescue StandardError, ScriptError => e
            warn "[SeoulSpace-Extension-Manager] Legacy migration check failed: #{e.class}: #{e.message}"
          end

          begin
            cleanup_restart_required = cleanup_pending_legacy_sources
          rescue StandardError, ScriptError => e
            warn "[SeoulSpace-Extension-Manager] Legacy cleanup failed: #{e.class}: #{e.message}"
          end

          @migration_restart_required = migration_restart_required || cleanup_restart_required
          autoload_installed_extensions(visible_remotes)
          true
        ensure
          @initialized = true
          @initializing = false
        end
      end

      def load_extension(extension_id, check_updates: true)
        metadata = installed_metadata(extension_id)
        raise "Extension is not installed in #{MANAGED_FOLDER_NAME}: #{extension_id}" unless metadata

        remotes = try_manifest_extensions if check_updates
        if check_updates && remotes
          remote = remotes.find { |item| item['id'] == extension_id }
          metadata = auto_update_managed_extension(metadata, remote) if remote
        end

        unless metadata_runtime_compatible?(metadata)
          @load_states[extension_id] = 'incompatible'
          raise "Installed extension is incompatible with Ruby #{runtime_ruby_abi} (#{runtime_platform})"
        end

        load_installed_extension(metadata)
      end

      def download_file(url, destination)
        URI.open(url) do |source|
          File.open(destination, 'wb') { |target| IO.copy_stream(source, target) }
        end
      end
      private_class_method :download_file

      def verify_download_checksum!(path, expected_sha256)
        expected = expected_sha256.to_s.strip.downcase
        return true if expected.empty?
        raise 'Invalid SHA-256 in manifest' unless expected.match?(/\A[0-9a-f]{64}\z/)

        actual = Digest::SHA256.file(path).hexdigest
        raise "RBZ checksum mismatch: expected #{expected}, got #{actual}" unless actual == expected

        true
      end
      private_class_method :verify_download_checksum!

      def package_download_url(remote)
        extension_id = validated_extension_id(remote['id'])
        "#{RAW_REPOSITORY_URL}/rbz/#{extension_id}/#{package_filename(remote)}"
      end
      private_class_method :package_download_url

      def package_filename(remote)
        declared_url = remote['download_url'].to_s
        raise "download_url missing: #{remote['id']}" if declared_url.empty?

        filename = File.basename(URI.parse(declared_url).path)
        unless filename.match?(/\A[A-Za-z0-9][A-Za-z0-9._-]*\.rbz\z/i)
          raise "Invalid download_url: #{declared_url}"
        end

        filename
      rescue URI::InvalidURIError => e
        raise ArgumentError, "Invalid download_url for #{remote['id']}: #{e.message}"
      end
      private_class_method :package_filename

      def read_offline_package(archive_path)
        expanded_archive = File.expand_path(archive_path.to_s)
        unless File.file?(expanded_archive) && File.extname(expanded_archive).casecmp?('.rbz')
          raise ArgumentError, "Invalid offline RBZ: #{archive_path}"
        end

        temp_dir = Dir.mktmpdir('seoul_space_offline_package_')
        ZipArchive.extract(expanded_archive, temp_dir)

        metadata_path = File.join(temp_dir, PACKAGE_METADATA_FILENAME)
        raise "RBZ package metadata missing: #{PACKAGE_METADATA_FILENAME}" unless File.file?(metadata_path)
        if File.size(metadata_path) > MAX_PACKAGE_METADATA_SIZE
          raise "RBZ package metadata is too large: #{PACKAGE_METADATA_FILENAME}"
        end

        metadata = JSON.parse(File.read(metadata_path, encoding: 'UTF-8'))
        package = validated_offline_package_metadata(metadata)
        validate_extracted_package!(temp_dir, package)
        package.merge(
          'archive_path' => expanded_archive,
          'source' => 'offline'
        )
      rescue JSON::ParserError => e
        raise "Invalid #{PACKAGE_METADATA_FILENAME}: #{e.message}"
      ensure
        FileUtils.rm_rf(temp_dir) if temp_dir && Dir.exist?(temp_dir)
      end
      private_class_method :read_offline_package

      def validated_offline_package_metadata(metadata)
        raise "#{PACKAGE_METADATA_FILENAME} must contain a JSON object" unless metadata.is_a?(Hash)
        unless metadata['schema_version'] == PACKAGE_SCHEMA_VERSION
          raise "Unsupported package schema_version: #{metadata['schema_version']}"
        end

        extension_id = validated_extension_id(metadata['id'])
        if extension_id == MANAGER_EXTENSION_ID
          raise 'The Extension Manager cannot be installed from the offline package folder'
        end

        name = required_metadata_text(metadata, 'name')
        version = required_metadata_text(metadata, 'version')
        Gem::Version.new(version)
        loader = validated_relative_path(metadata['loader'], 'loader', single_component: true)
        source_dir = validated_relative_path(metadata['source_dir'], 'source_dir', single_component: true)
        raise "Invalid loader: #{loader}" unless File.extname(loader).casecmp?('.rb')
        if source_dir.casecmp?(MANAGED_FOLDER_NAME)
          raise ArgumentError, "source_dir cannot be #{MANAGED_FOLDER_NAME}"
        end

        {
          'id' => extension_id,
          'name' => name,
          'version' => version,
          'loader' => loader,
          'source_dir' => source_dir,
          'description' => metadata['description'].to_s,
          'category' => metadata['category'].to_s,
          'distribution' => 'active',
          'visibility' => 'visible'
        }.tap do |package|
          %w[artifact_id ruby_abi platform].each do |field|
            value = metadata[field].to_s.strip
            package[field] = value unless value.empty?
          end
        end
      rescue ArgumentError => e
        raise ArgumentError, "Invalid #{PACKAGE_METADATA_FILENAME}: #{e.message}"
      end
      private_class_method :validated_offline_package_metadata

      def required_metadata_text(metadata, field)
        value = metadata[field].to_s.strip
        raise "Package metadata field is missing: #{field}" if value.empty?

        value
      end
      private_class_method :required_metadata_text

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
          write_metadata(target_source, remote)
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
        remote_updated_at = remote['rbz_updated_at'].to_s.strip
        metadata['rbz_updated_at'] = remote_updated_at unless remote_updated_at.empty?
        %w[description category distribution artifact_id ruby_abi platform sha256].each do |field|
          value = remote[field].to_s.strip
          metadata[field] = value unless value.empty?
        end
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

      def manager_metadata
        path = File.join(__dir__, METADATA_FILENAME)
        return nil unless File.file?(path)

        metadata = JSON.parse(File.read(path, encoding: 'UTF-8'))
        return nil unless metadata['id'] == MANAGER_EXTENSION_ID

        metadata
      rescue JSON::ParserError => e
        warn "[SeoulSpace-Extension-Manager] Invalid manager metadata: #{e.message}"
        nil
      end
      private_class_method :manager_metadata

      def same_version_auto_update_available?(remote, metadata)
        return false unless metadata

        remote_version = remote['version'].to_s
        local_version = metadata['version'].to_s
        return false if remote_version.empty? || local_version.empty?
        return false unless Gem::Version.new(remote_version) == Gem::Version.new(local_version)

        remote_updated_at = parse_timestamp(remote['rbz_updated_at'])
        local_reference_at =
          parse_timestamp(metadata['rbz_updated_at']) ||
          parse_timestamp(metadata['installed_at'])
        return false unless remote_updated_at && local_reference_at

        remote_updated_at > local_reference_at
      rescue ArgumentError => e
        warn "[SeoulSpace-Extension-Manager] Invalid auto-update metadata for #{remote['id']}: #{e.message}"
        false
      end
      private_class_method :same_version_auto_update_available?

      def auto_update_managed_extension(metadata, remote)
        return metadata unless remote

        resolved_remote = resolve_remote_artifact(remote, strict: false)
        unless resolved_remote && declared_runtime_compatible?(resolved_remote)
          @load_states[metadata['id']] = 'incompatible'
          return metadata
        end

        needs_install =
          artifact_mismatch?(metadata, resolved_remote) ||
          same_version_auto_update_available?(resolved_remote, metadata)
        return metadata unless needs_install

        install_extension(metadata['id'], remote: resolved_remote)
        installed_metadata(metadata['id']) || metadata
      rescue StandardError, ScriptError => e
        warn "[SeoulSpace-Extension-Manager] Auto-update failed for #{metadata['id']}: #{e.class}: #{e.message}"
        metadata
      end
      private_class_method :auto_update_managed_extension

      def artifact_mismatch?(metadata, resolved_remote)
        artifact_id = resolved_remote&.[]('artifact_id').to_s
        return false if artifact_id.empty?

        metadata['artifact_id'].to_s != artifact_id ||
          metadata['ruby_abi'].to_s != resolved_remote['ruby_abi'].to_s ||
          metadata['platform'].to_s != resolved_remote['platform'].to_s
      end
      private_class_method :artifact_mismatch?

      def declared_runtime_compatible?(record)
        ruby_abi = record['ruby_abi'].to_s
        platform = record['platform'].to_s
        return true if ruby_abi.empty? && platform.empty?

        ruby_abi == runtime_ruby_abi && platform == runtime_platform
      end
      private_class_method :declared_runtime_compatible?

      def metadata_runtime_compatible?(metadata)
        ruby_abi = metadata['ruby_abi'].to_s
        platform = metadata['platform'].to_s
        if ruby_abi.empty? && platform.empty?
          return !installed_native_binary?(metadata)
        end

        ruby_abi == runtime_ruby_abi && platform == runtime_platform
      end
      private_class_method :metadata_runtime_compatible?

      def installed_native_binary?(metadata)
        extension_id = metadata['id'].to_s
        return false if extension_id.empty?

        install_dir = extension_install_dir(extension_id)
        Dir.glob(File.join(install_dir, '**', '*.so')).any?
      end
      private_class_method :installed_native_binary?

      def parse_timestamp(value)
        text = value.to_s.strip
        return nil if text.empty?

        Time.iso8601(text)
      rescue ArgumentError
        nil
      end
      private_class_method :parse_timestamp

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
        unless metadata_runtime_compatible?(metadata)
          @load_states[extension_id] = 'incompatible'
          raise "Extension #{extension_id} is incompatible with Ruby #{runtime_ruby_abi} (#{runtime_platform})"
        end

        loader = validated_relative_path(metadata['loader'], 'loader')
        loader_path = File.join(extension_install_dir(extension_id), loader)
        raise "Extension loader not found: #{loader_path}" unless File.file?(loader_path)

        Kernel.load(loader_path)
        registered = registered_extension(metadata['name'], managed: true)
        unless registered
          raise "Extension did not register itself: #{metadata['name']}\n\n" \
                'SketchUp을 재시작한 후 다시 시도해 주세요.'
        end

        registered.check unless registered.loaded?
        raise "Extension did not load: #{metadata['name']}" unless registered.loaded?

        @load_states[extension_id] = 'loaded'
        true
      rescue StandardError, ScriptError
        @load_states[extension_id] = 'error'
        raise
      end
      private_class_method :load_installed_extension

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
        normalized_path = normalize_path(path)
        normalized_root = normalize_path(root).sub(%r{/+\z}, '')
        normalized_path.start_with?("#{normalized_root}/")
      rescue StandardError
        false
      end

      def normalize_path(path)
        File.expand_path(path.to_s).tr('\\', '/').downcase.sub(%r{/+\z}, '')
      end
      private_class_method :normalize_path
      private_class_method :managed_registered_extension?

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
