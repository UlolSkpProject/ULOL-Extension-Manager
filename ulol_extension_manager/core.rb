require_relative 'update_service'
require_relative 'ui/manager_dialog'

module ULOL
  module ExtensionManager

    class << self

      def show_dialog
        service = UpdateService.new
        rows = service.build_status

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

      ::UI.menu('Extensions').add_item(
        'ULOL Extension Manager'
      ) {
        show_dialog
      }

      @menu_loaded = true

    end

  end
end