# frozen_string_literal: true
 
require 'json'
require 'minitest/autorun'
require 'tmpdir'
require 'zlib'
require_relative '../ulol_extension_manager/update_service'

unless defined?(Sketchup)
  module Sketchup
    class << self
      attr_accessor :test_plugins_dir

      def extensions
        []
      end

      def find_support_file(name)
        name == 'Plugins' ? test_plugins_dir : nil
      end

      def read_default(section, key, default = nil)
        preferences.fetch([section, key], default)
      end

      def write_default(section, key, value)
        preferences[[section, key]] = value
      end

      private

      def preferences
        @preferences ||= {}
      end
    end
  end
end

require_relative '../ulol_extension_manager/ui/manager_dialog'

class OfflinePackageTest < Minitest::Test
  UpdateService = ULOL::ExtensionManager::UpdateService

  def test_reads_package_metadata_from_rbz
    Dir.mktmpdir do |dir|
      archive = File.join(dir, 'demo-1.2.3.rbz')
      write_rbz(archive, valid_entries)

      package = UpdateService.send(:read_offline_package, archive)

      assert_equal 'demo', package['id']
      assert_equal '1.2.3', package['version']
      assert_equal 'demo.rb', package['loader']
      assert_equal 'demo', package['source_dir']
      assert_equal 'offline', package['source']
      assert_equal File.expand_path(archive), package['archive_path']
    end
  end

  def test_scans_only_top_level_rbz_files
    Dir.mktmpdir do |dir|
      write_rbz(File.join(dir, 'demo.rbz'), valid_entries)
      write_rbz(File.join(dir, 'ignored.zip'), valid_entries)
      nested = File.join(dir, 'nested')
      Dir.mkdir(nested)
      write_rbz(File.join(nested, 'nested.rbz'), valid_entries('nested'))

      packages, errors = UpdateService.scan_offline_packages(dir)

      assert_empty errors
      assert_equal ['demo'], packages.map { |package| package['id'] }
    end
  end

  def test_rejects_rbz_without_package_metadata
    Dir.mktmpdir do |dir|
      archive = File.join(dir, 'missing-metadata.rbz')
      write_rbz(archive, 'demo.rb' => '# loader', 'demo/main.rb' => '# source')

      packages, errors = UpdateService.scan_offline_packages(dir)

      assert_empty packages
      assert_equal 1, errors.length
      assert_includes errors.first, UpdateService::PACKAGE_METADATA_FILENAME
    end
  end

  def test_rejects_every_package_with_a_duplicate_extension_id
    Dir.mktmpdir do |dir|
      write_rbz(File.join(dir, 'demo-a.rbz'), valid_entries)
      write_rbz(File.join(dir, 'demo-b.rbz'), valid_entries)

      packages, errors = UpdateService.scan_offline_packages(dir)

      assert_empty packages
      assert_equal 1, errors.length
      assert_includes errors.first, 'Duplicate offline extension id demo'
    end
  end

  def test_rejects_package_when_declared_files_are_missing
    Dir.mktmpdir do |dir|
      archive = File.join(dir, 'broken.rbz')
      entries = valid_entries.reject { |name, _| name == 'demo.rb' }
      write_rbz(archive, entries)

      packages, errors = UpdateService.scan_offline_packages(dir)

      assert_empty packages
      assert_includes errors.first, 'RBZ loader missing'
    end
  end

  def test_installs_and_uninstalls_offline_without_remote_manifest
    Dir.mktmpdir do |dir|
      package_dir = File.join(dir, 'packages')
      plugins_dir = File.join(dir, 'Plugins')
      Dir.mkdir(package_dir)
      Dir.mkdir(plugins_dir)
      write_rbz(File.join(package_dir, 'demo.rbz'), valid_entries)

      Sketchup.test_plugins_dir = plugins_dir
      UpdateService.set_offline_folder(package_dir)
      original_find_remote = UpdateService.method(:find_remote_extension)
      UpdateService.define_singleton_method(:find_remote_extension) do |_extension_id, _remotes = nil|
        raise 'Remote manifest must not be used'
      end

      assert UpdateService.install_offline_extension('demo')
      install_dir = File.join(plugins_dir, 'SeoulSpaceTools', 'demo')
      assert File.file?(File.join(install_dir, 'demo.rb'))
      assert File.directory?(File.join(install_dir, 'demo'))
      assert File.file?(File.join(install_dir, '.seoul_space_extension.json'))

      deleted = UpdateService.uninstall_extension('demo')
      assert_includes deleted, install_dir
      refute Dir.exist?(install_dir)
    ensure
      UpdateService.define_singleton_method(:find_remote_extension, original_find_remote) if original_find_remote
    end
  end

  def test_catalog_mode_is_persisted_and_validated
    assert_equal 'online', UpdateService.set_catalog_mode('online')
    assert_equal 'online', UpdateService.catalog_mode
    assert_equal 'offline', UpdateService.set_catalog_mode('offline')
    assert_equal 'offline', UpdateService.catalog_mode
    assert_raises(ArgumentError) { UpdateService.set_catalog_mode('invalid') }
  end

  def test_unavailable_online_catalog_forces_and_locks_offline_mode
    Dir.mktmpdir do |dir|
      Sketchup.test_plugins_dir = dir
      UpdateService.set_catalog_mode('online')
      original_try_manifest = UpdateService.method(:try_manifest_extensions)
      UpdateService.define_singleton_method(:try_manifest_extensions) { nil }

      dialog = ULOL::ExtensionManager::ManagerDialog.new
      dialog.send(:refresh_rows)

      assert_equal 'offline', UpdateService.catalog_mode
      assert_equal 'offline', dialog.instance_variable_get(:@catalog_mode)
      refute dialog.instance_variable_get(:@online_available)
    ensure
      UpdateService.define_singleton_method(:try_manifest_extensions, original_try_manifest) if original_try_manifest
    end
  end

  private

  def valid_entries(id = 'demo')
    metadata = {
      'schema_version' => 1,
      'id' => id,
      'name' => id.capitalize,
      'version' => '1.2.3',
      'loader' => "#{id}.rb",
      'source_dir' => id,
      'description' => 'Offline test package'
    }

    {
      'seoul_space_package.json' => JSON.generate(metadata),
      "#{id}.rb" => '# loader',
      "#{id}/main.rb" => '# source'
    }
  end

  def write_rbz(path, entries)
    local_data = +''.b
    central_data = +''.b

    entries.each do |name, content|
      encoded_name = name.b
      encoded_content = content.b
      crc32 = Zlib.crc32(encoded_content)
      offset = local_data.bytesize

      local_data << [0x04034b50, 20, 0, 0, 0, 0, crc32,
                     encoded_content.bytesize, encoded_content.bytesize,
                     encoded_name.bytesize, 0].pack('VvvvvvVVVvv')
      local_data << encoded_name << encoded_content

      central_data << [0x02014b50, 20, 20, 0, 0, 0, 0, crc32,
                       encoded_content.bytesize, encoded_content.bytesize,
                       encoded_name.bytesize, 0, 0, 0, 0, 0, offset]
                      .pack('VvvvvvvVVVvvvvvVV')
      central_data << encoded_name
    end

    eocd = [0x06054b50, 0, 0, entries.length, entries.length,
            central_data.bytesize, local_data.bytesize, 0].pack('VvvvvVVv')
    File.binwrite(path, local_data << central_data << eocd)
  end
end
