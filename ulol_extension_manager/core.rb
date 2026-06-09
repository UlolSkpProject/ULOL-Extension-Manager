require_relative 'update_service'
require_relative 'ui/manager_dialog'

module ULOL
  module ExtensionManager
    class << self
      def show_dialog
        ManagerDialog.show
      rescue StandardError => e
        ::UI.messagebox(
          "ULOL Extension Manager 실행 실패\n\n" \
          "#{e.class}\n" \
          "#{e.message}"
        )
      end
    end

    unless defined?(@menu_loaded)
      ::UI.menu('Extensions').add_item(EXTENSION_NAME) do
        show_dialog
      end

      icon_path = File.join(__dir__, 'icons', 'icon.png')

      cmd = ::UI::Command.new(EXTENSION_NAME) do
        show_dialog
      end

      cmd.small_icon = icon_path
      cmd.large_icon = icon_path
      cmd.tooltip = EXTENSION_NAME
      cmd.status_bar_text = EXTENSION_DESCRIPTION

      toolbar = ::UI::Toolbar.new(EXTENSION_NAME)
      toolbar.add_item(cmd)
      toolbar.show

      ::UI.start_timer(1.0, false) do
        ManagerDialog.show_if_update_available
      end

      @menu_loaded = true
    end
  end
end