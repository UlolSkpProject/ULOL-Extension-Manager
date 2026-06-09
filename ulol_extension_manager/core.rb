require_relative 'update_service'
require_relative 'ui/manager_dialog'

module ULOL
  module ExtensionManager

    class << self

      def show_dialog
        rows = UpdateService.build_status

        ManagerDialog.new(rows).show
      rescue StandardError => e
        ::UI.messagebox(
          "ULOL Extension Manager 실행 실패\n\n" \
          "#{e.class}\n" \
          "#{e.message}"
        )
      end

    end

    unless defined?(@menu_loaded)

      ::UI.menu('Extensions').add_item('ULOL Extension Manager') {
        show_dialog
      }

      icon_path = File.join(__dir__, 'icons', 'icon.png')
      cmd = ::UI::Command.new('ULOL Extension Manager') {
        ULOL::ExtensionManager.show_dialog
      }
      cmd.small_icon = icon_path
      cmd.large_icon = icon_path
      cmd.tooltip    = 'ULOL Extension Manager'
      cmd.status_bar_text = EXTENSION_DESCRIPTION

      toolbar = ::UI::Toolbar.new('ULOL Extension Manager')
      toolbar.add_item(cmd)
      toolbar.show

      UI.start_timer(1.0, false) do
        ULOL::ExtensionManager::ManagerDialog.show_if_update_available
      end
      @menu_loaded = true

    end

  end
end