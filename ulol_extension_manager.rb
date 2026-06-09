require 'sketchup.rb'
require 'extensions.rb'

module ULOL
  module ExtensionManager
    EXTENSION_NAME = 'ULOL Extension Manager'.freeze
    EXTENSION_VERSION = '1.1.1'.freeze
    EXTENSION_DESCRIPTION = "2026 AI활용 공간정보구축사업 Custom Extension 용 Manager"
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