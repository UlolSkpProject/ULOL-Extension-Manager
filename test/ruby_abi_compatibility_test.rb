# frozen_string_literal: true

require 'digest'
require 'minitest/autorun'
require 'tempfile'
require_relative '../ulol_extension_manager/update_service'

class RubyAbiCompatibilityTest < Minitest::Test
  UpdateService = ULOL::ExtensionManager::UpdateService

  def setup
    @runtime_ruby_abi = UpdateService.method(:runtime_ruby_abi)
    @runtime_platform = UpdateService.method(:runtime_platform)
    UpdateService.define_singleton_method(:runtime_ruby_abi) { '3.4' }
    UpdateService.define_singleton_method(:runtime_platform) { 'win64' }
  end

  def teardown
    UpdateService.define_singleton_method(:runtime_ruby_abi, @runtime_ruby_abi)
    UpdateService.define_singleton_method(:runtime_platform, @runtime_platform)
  end

  def test_selects_matching_native_artifact
    resolved = UpdateService.resolve_remote_artifact(native_remote)

    assert_equal 'ruby34-win64', resolved['artifact_id']
    assert_equal '3.4', resolved['ruby_abi']
    assert_equal 'https://example.test/ruby34.rbz', resolved['download_url']
  end

  def test_rejects_extension_without_matching_abi
    remote = native_remote
    remote['artifacts'] = [remote['artifacts'].first]

    assert_nil UpdateService.resolve_remote_artifact(remote, strict: false)
    assert_raises(RuntimeError) { UpdateService.resolve_remote_artifact(remote) }
  end

  def test_pure_ruby_extension_remains_universal
    remote = { 'id' => 'pure', 'download_url' => 'https://example.test/pure.rbz' }

    assert_same remote, UpdateService.resolve_remote_artifact(remote)
    assert UpdateService.send(:declared_runtime_compatible?, remote)
  end

  def test_verifies_download_checksum
    Tempfile.create('extension-rbz') do |file|
      file.binmode
      file.write('rbz payload')
      file.flush
      digest = Digest::SHA256.file(file.path).hexdigest

      assert UpdateService.send(:verify_download_checksum!, file.path, digest)
      assert_raises(RuntimeError) do
        UpdateService.send(:verify_download_checksum!, file.path, '0' * 64)
      end
    end
  end

  private

  def native_remote
    {
      'id' => 'native',
      'artifacts' => [
        {
          'id' => 'ruby32-win64',
          'ruby_abi' => '3.2',
          'platform' => 'win64',
          'download_url' => 'https://example.test/ruby32.rbz',
          'sha256' => 'a' * 64
        },
        {
          'id' => 'ruby34-win64',
          'ruby_abi' => '3.4',
          'platform' => 'win64',
          'download_url' => 'https://example.test/ruby34.rbz',
          'sha256' => 'b' * 64
        }
      ]
    }
  end
end
