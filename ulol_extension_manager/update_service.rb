# encoding: UTF-8

require 'json'
require 'open-uri'
require 'tmpdir'
require 'fileutils'

module ULOL
  module ExtensionManager
    class UpdateService

      MANIFEST_URL =
        'https://ulolskpproject.github.io/ULOL-Extension-Repository/manifest.json'.freeze

      def fetch_manifest
        json_text = URI.open(MANIFEST_URL).read
        JSON.parse(json_text)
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
        manifest = fetch_manifest

        manifest['extensions'].map do |remote|
          installed =
            ::Sketchup.extensions.find { |ext| ext.name == remote['name'] }

          local_version = installed&.version

          status =
            if installed.nil?
              'not_installed'
            elsif Gem::Version.new(remote['version']) > Gem::Version.new(local_version)
              'update_available'
            else
              'up_to_date'
            end

          remote.merge(
            'local_version' => local_version,
            'status' => status
          )
        end
      end

      def install_extension(extension_id)
        manifest = fetch_manifest

        remote =
          manifest['extensions'].find { |ext| ext['id'] == extension_id }

        raise "Extension not found: #{extension_id}" unless remote

        download_url = remote['download_url']
        filename = File.basename(URI.parse(download_url).path)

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
        manifest = fetch_manifest

        remote =
          manifest['extensions'].find { |ext| ext['id'] == extension_id }

        raise "Extension not found: #{extension_id}" unless remote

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

    end
  end
end