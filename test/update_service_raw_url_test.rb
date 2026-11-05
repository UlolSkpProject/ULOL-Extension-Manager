# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../ulol_extension_manager/update_service'
require_relative '../ulol_extension_manager/ui/manager_dialog'

class UpdateServiceRawUrlTest < Minitest::Test
  UpdateService = ULOL::ExtensionManager::UpdateService

  def test_manifest_uses_raw_github
    assert_equal(
      'https://raw.githubusercontent.com/UlolSkpProject/ULOL-Extension-Repository/refs/heads/main/manifest.json',
      UpdateService::MANIFEST_URL
    )
  end

  def test_user_manual_uses_raw_github
    assert_equal(
      'https://raw.githubusercontent.com/UlolSkpProject/ULOL-Extension-Repository/refs/heads/main/manual/SeoulSpace_Tools_User_Manual.pdf',
      ULOL::ExtensionManager::ManagerDialog::USER_MANUAL_URL
    )
  end

  def test_package_url_is_built_from_manifest_metadata
    remote = {
      'id' => 'better_ruby_console',
      'download_url' => 'https://legacy.invalid/rbz/better_ruby_console/Better_Ruby_Console-1.0.1.rbz'
    }

    assert_equal(
      'https://raw.githubusercontent.com/UlolSkpProject/ULOL-Extension-Repository/refs/heads/main/rbz/better_ruby_console/Better_Ruby_Console-1.0.1.rbz',
      UpdateService.send(:package_download_url, remote)
    )
  end

  def test_manifest_download_url_is_replaced_with_raw_github
    manifest = {
      'extensions' => [
        {
          'id' => 'better_ruby_console',
          'name' => 'Better Ruby Console',
          'version' => '1.0.1',
          'download_url' => 'https://legacy.invalid/Better_Ruby_Console-1.0.1.rbz'
        }
      ]
    }

    original_fetch_manifest = UpdateService.method(:fetch_manifest)
    UpdateService.define_singleton_method(:fetch_manifest) { manifest }
    extension = UpdateService.manifest_extensions.first

    assert_equal(
      'https://raw.githubusercontent.com/UlolSkpProject/ULOL-Extension-Repository/refs/heads/main/rbz/better_ruby_console/Better_Ruby_Console-1.0.1.rbz',
      extension['download_url']
    )
  ensure
    UpdateService.define_singleton_method(:fetch_manifest, original_fetch_manifest)
  end

  def test_package_filename_must_be_an_rbz
    remote = {
      'id' => 'better_ruby_console',
      'download_url' => 'https://legacy.invalid/not-an-extension.zip'
    }

    error = assert_raises(RuntimeError) do
      UpdateService.send(:package_download_url, remote)
    end
    assert_match('Invalid download_url', error.message)
  end
end
