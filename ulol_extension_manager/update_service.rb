# encoding: UTF-8

require 'json'
require 'open-uri'
require 'tmpdir'
require 'fileutils'

module ULOL
  module ExtensionManager
    module UpdateService
      module_function

      MANAGER_EXTENSION_ID = 'ulol_extension_manager'.freeze
      MANIFEST_URL = 'https://ulolskpproject.github.io/ULOL-Extension-Repository/manifest.json'.freeze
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

        unless extensions.is_a?(Array)
          raise 'manifest.extensions must be an Array'
        end

        extensions
      end

      def visible_extensions
        manifest_extensions.select do |ext|
          !HIDDEN_EXTENSION_IDS.include?(ext['id']) &&
            ext.fetch('visibility', 'visible') != 'hidden'
        end
      end

      def installed_extensions
        ::Sketchup.extensions.map do |ext|
          {
            name: ext.name,
            version: ext.version,
            loaded: ext.loaded?
          }
        end
      end

      def build_status
        visible_extensions.map do |remote|
          installed =
            ::Sketchup.extensions.find do |ext|
              ext.name == remote['name']
            end

          local_version = installed&.version
          remote_version = remote['version']

          status =
            if installed.nil?
              'not_installed'
            elsif local_version.nil?
              'update_available'
            elsif Gem::Version.new(remote_version) > Gem::Version.new(local_version)
              'update_available'
            else
              'up_to_date'
            end

          remote.merge(
            'local_version' => local_version,
            'status' => status,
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
        remote =
          manifest_extensions.find do |ext|
            ext['id'] == extension_id
          end

        raise "Extension not found: #{extension_id}" unless remote

        remote
      end

      def install_extension(extension_id)
        remote = find_remote_extension(extension_id)

        download_url = remote['download_url']
        raise "download_url missing: #{extension_id}" if download_url.to_s.empty?

        filename = File.basename(URI.parse(download_url).path)
        raise "Invalid download_url: #{download_url}" if filename.to_s.empty?

        temp_dir = File.join(Dir.tmpdir, 'ulol_extension_manager')
        FileUtils.mkdir_p(temp_dir)

        temp_rbz = File.join(temp_dir, filename)

        URI.open(download_url) do |source|
          File.binwrite(temp_rbz, source.read)
        end

        result =
          ::Sketchup.install_from_archive(
            temp_rbz,
            false
          )

        File.delete(temp_rbz) if File.exist?(temp_rbz)

        result
      end

      def uninstall_extension(extension_id)
        remote = find_remote_extension(extension_id)

        loader = remote['loader']
        source_dir = remote['source_dir']

        raise "loader missing: #{extension_id}" if loader.to_s.empty?
        raise "source_dir missing: #{extension_id}" if source_dir.to_s.empty?

        plugins_dir = ::Sketchup.find_support_file('Plugins')

        loader_path = File.join(plugins_dir, loader)
        source_dir_path = File.join(plugins_dir, source_dir)

        deleted = []

        if File.exist?(loader_path)
          File.delete(loader_path)
          deleted << loader_path
        end

        if Dir.exist?(source_dir_path)
          FileUtils.rm_rf(source_dir_path)
          deleted << source_dir_path
        end

        deleted
      end

      def any_update_available?(current_manager_version)
        manager_status = manager_update_status(current_manager_version)
        manager_has_update = manager_status && manager_status['update_available']
        extension_has_update = build_status.any? { |row| row['status'] == 'update_available' }

        manager_has_update || extension_has_update
      end

    end
  end
end
