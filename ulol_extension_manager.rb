require 'sketchup.rb'
require 'extensions.rb'

module ULOL
  module ExtensionManager

    EXTENSION_NAME = 'ULOL Extension Manager'.freeze
    EXTENSION_VERSION = '1.0.0'.freeze

    EXTENSION = SketchupExtension.new(
      EXTENSION_NAME,
      File.join(__dir__, 'ulol_extension_manager', 'core')
    )

    EXTENSION.version = EXTENSION_VERSION

    Sketchup.register_extension(
      EXTENSION,
      true
    )

  end
end