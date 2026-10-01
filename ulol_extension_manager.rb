require 'sketchup.rb'
require 'extensions.rb'

module ULOL
  module ExtensionManager
    set_constant = lambda do |name, value|
      remove_const(name) if const_defined?(name, false)
      const_set(name, value)
    end

    set_constant.call(:EXTENSION_NAME, 'SeoulSpace Extension Manager'.freeze)
    set_constant.call(:EXTENSION_VERSION, '1.0.3'.freeze)
    set_constant.call(
      :EXTENSION_DESCRIPTION,
      '2026 AI활용 공간정보 구축 업무를 위한 SeoulSpace SketchUp Extension 모음 관리자'.freeze
    )
    set_constant.call(:EXTENSION_CREATOR, 'ULOL'.freeze)

    extension_already_registered = const_defined?(:EXTENSION, false)
    extension =
      if extension_already_registered
        const_get(:EXTENSION)
      else
        SketchupExtension.new(
          EXTENSION_NAME,
          File.join(__dir__, 'ulol_extension_manager', 'core')
        )
      end

    extension.creator     = EXTENSION_CREATOR
    extension.description = EXTENSION_DESCRIPTION
    extension.version     = EXTENSION_VERSION
    extension.copyright   = ''

    unless extension_already_registered
      const_set(:EXTENSION, extension)
      Sketchup.register_extension(extension, true)
    end

    def self.reload_runtime!
      @manager_initialization_scheduled = false

      runtime_root = File.join(__dir__, 'ulol_extension_manager')
      runtime_files = [
        'seoul_space_toolbar.rb',
        'zip_archive.rb',
        'update_service.rb',
        File.join('ui', 'manager_dialog.rb'),
        'core.rb'
      ]

      runtime_files.each do |relative_path|
        Kernel.load(File.join(runtime_root, relative_path))
      end

      true
    end
  end
end
