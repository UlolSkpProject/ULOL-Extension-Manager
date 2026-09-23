require 'sketchup.rb'
require 'extensions.rb'

module ULOL
  module ExtensionManager
    EXTENSION_NAME = 'SeoulSpace Extension Manager'.freeze
    EXTENSION_VERSION = '1.0.1'.freeze
    EXTENSION_DESCRIPTION = "2026 AI활용 공간정보 구축 업무를 위한 SeoulSpace SketchUp Extension 모음 관리자"
    EXTENSION_CREATOR = "ULOL"

    EXTENSION = SketchupExtension.new(
      EXTENSION_NAME,
      File.join(__dir__, 'ulol_extension_manager', 'core')
    )

    EXTENSION.creator     = EXTENSION_CREATOR
    EXTENSION.description = EXTENSION_DESCRIPTION
    EXTENSION.version     = EXTENSION_VERSION
    EXTENSION.copyright   = ""

    Sketchup.register_extension(
      EXTENSION,
      true
    )
  end
end
