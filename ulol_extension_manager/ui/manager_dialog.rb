# encoding: UTF-8

require 'json'

module ULOL
  module ExtensionManager
    class ManagerDialog
      WIDTH = 980
      HEIGHT = 520

      class << self
        def show
          return if instance.visible?

          UpdateService.initialize_managed_extensions
          instance.show_dialog
        end

        def show_if_update_available
          UpdateService.initialize_managed_extensions
          instance.show_if_update_available
        rescue StandardError => e
          warn "[SeoulSpace-Extension-Manager] Auto update check failed: #{e.class}: #{e.message}"
          warn e.backtrace&.first
        end

        private

        def instance
          @instance ||= new
        end
      end

      def initialize
        @rows = []
        @dialog = nil
        @callbacks_registered = false
        @startup_update_message = nil
      end

      def show_dialog
        refresh_rows
        ensure_dialog
        register_callbacks
        @dialog.set_file(html_path)
        @dialog.show
      end

      def show_if_update_available
        return if visible?

        updates = update_rows
        return if updates.empty?

        @startup_update_message = build_update_message(updates)
        show_dialog
      end

      def visible?
        @dialog && @dialog.visible?
      end

      private

      def ensure_dialog
        return if @dialog

        @dialog = ::UI::HtmlDialog.new(
          dialog_title: ULOL::ExtensionManager::EXTENSION_NAME,
          preferences_key: 'ULOL_ExtensionManager',
          scrollable: false,
          resizable: true,
          width: WIDTH,
          height: HEIGHT,
          style: ::UI::HtmlDialog::STYLE_DIALOG
        )

        @dialog.set_on_closed do
          @dialog = nil
          @callbacks_registered = false
        end
      end

      def register_callbacks
        return if @callbacks_registered

        @dialog.add_action_callback('ready') do |_|
          push_rows
          show_startup_update_modal_if_pending
        end

        @dialog.add_action_callback('install_extension') do |_ctx, id, mode|
          install_extension(id, mode)
        end

        @dialog.add_action_callback('uninstall_extension') do |_ctx, extension_id|
          uninstall_extension(extension_id)
        end

        @dialog.add_action_callback('set_extension_autoload') do |_ctx, extension_id, enabled|
          set_extension_autoload(extension_id, enabled)
        end

        @dialog.add_action_callback('load_extension') do |_ctx, extension_id|
          run_extension(extension_id, :load)
        end

        @dialog.add_action_callback('reload_extension') do |_ctx, extension_id|
          run_extension(extension_id, :reload)
        end

        @dialog.add_action_callback('open_info') do |_ctx, extension_id|
          open_info(extension_id)
        end

        @dialog.add_action_callback('open_developer_page') do |_|
          url = UpdateService.manager_remote&.[]('release_note').to_s.strip

          if url.empty?
            show_modal('Developer Notes', 'Developer Notes URL을 찾을 수 없습니다.', 'warning')
            next
          end

          ::UI.openURL(url)
        end

        @dialog.add_action_callback('update_manager') do |_ctx|
          update_manager
        end

        @callbacks_registered = true
      end

      def install_extension(id, mode)
        UpdateService.install_extension(id)
        refresh_rows
        push_rows

        if mode == 'migrate'
          show_modal('마이그레이션 완료', "#{id}\n\nSketchUp을 재시작하면 SeoulSpaceTools에서 자동으로 로드됩니다.", 'warning')
        elsif mode == 'update'
          show_modal('업데이트 완료', "#{id}\n\nRuntime 열의 Reload 또는 Load 버튼으로 새 버전을 실행할 수 있습니다.", 'success')
        else
          show_modal('설치 완료', "#{id}\n\nRuntime 열의 Load 버튼으로 실행하거나 Load On Start를 켜세요.", 'success')
        end
      rescue StandardError => e
        show_modal('설치/업데이트 실패', "#{id}\n\n#{e.class}\n#{e.message}", 'error')
      end

      def uninstall_extension(extension_id)
        deleted = UpdateService.uninstall_extension(extension_id)
        refresh_rows
        push_rows

        message = "#{extension_id}\n\n삭제된 항목:\n#{deleted.join("\n")}\n\nSketchUp을 재시작해야 완전히 반영됩니다."
        show_modal('삭제 완료', message, 'warning')
      rescue StandardError => e
        show_modal('삭제 실패', "#{extension_id}\n\n#{e.class}\n#{e.message}\n\n#{e.backtrace&.first}", 'error')
      end

      def set_extension_autoload(extension_id, enabled)
        UpdateService.set_autoload(extension_id, enabled)
        refresh_rows
        push_rows
      rescue StandardError => e
        show_modal('Load On Start 설정 실패', "#{extension_id}\n\n#{e.class}\n#{e.message}", 'error')
      end

      def run_extension(extension_id, action)
        if action == :reload
          UpdateService.reload_extension(extension_id)
          title = 'Reload 완료'
        else
          UpdateService.load_extension(extension_id)
          title = 'Load 완료'
        end

        refresh_rows
        push_rows
        show_modal(title, extension_id, 'success')
      rescue StandardError, ScriptError => e
        refresh_rows
        push_rows
        show_modal('Extension 실행 실패', "#{extension_id}\n\n#{e.class}\n#{e.message}", 'error')
      end

      def open_info(extension_id)
        row = @rows.find { |item| item['id'] == extension_id }

        unless row
          show_modal('Info', "Info를 찾을 수 없습니다.\n\n#{extension_id}", 'warning')
          return
        end

        url = row['release_note'].to_s.strip

        if url.empty?
          show_modal('Info', "Info를 찾을 수 없습니다.\n\n#{extension_id}", 'warning')
          return
        end

        ::UI.openURL(url)
      end

      def update_manager
        UpdateService.install_extension(UpdateService::MANAGER_EXTENSION_ID)
        refresh_rows
        push_rows

        show_modal('업데이트 완료', "#{ULOL::ExtensionManager::EXTENSION_NAME}\n\nSketchUp을 재시작해야 정상 반영됩니다.", 'warning')
      rescue StandardError => e
        show_modal('업데이트 실패', "#{ULOL::ExtensionManager::EXTENSION_NAME}\n\n#{e.class}\n#{e.message}", 'error')
      end

      def refresh_rows
        @rows = UpdateService.build_status
      end

      def update_rows
        rows = UpdateService.build_status
        manager_status = UpdateService.manager_update_status(ULOL::ExtensionManager::EXTENSION_VERSION)

        updates = rows.select { |row| row['status'] == 'update_available' }

        if manager_status && manager_status['update_available']
          updates.unshift(
            'name' => ULOL::ExtensionManager::EXTENSION_NAME,
            'local_version' => manager_status['current_version'],
            'version' => manager_status['latest_version'],
            'status' => 'update_available'
          )
        end

        updates
      end

      def build_update_message(updates)
        lines = updates.map do |row|
          current = row['local_version'] || 'Unknown'
          latest = row['version'] || row['latest_version'] || 'Unknown'

          "- #{row['name']} : #{current} → #{latest}"
        end

        "업데이트 가능한 Extension이 있습니다.\n\n#{lines.join("\n")}"
      end

      def show_startup_update_modal_if_pending
        return if @startup_update_message.to_s.empty?

        message = @startup_update_message
        @startup_update_message = nil

        show_modal('Update Available', message, 'info')
      end

      def push_rows
        return unless @dialog && @dialog.visible?

        rows_json = JSON.generate(@rows)
        name_json = JSON.generate(ULOL::ExtensionManager::EXTENSION_NAME)
        version_json = JSON.generate(ULOL::ExtensionManager::EXTENSION_VERSION)
        description_json = JSON.generate(ULOL::ExtensionManager::EXTENSION_DESCRIPTION)
        manager_status_json = JSON.generate(UpdateService.manager_update_status(ULOL::ExtensionManager::EXTENSION_VERSION))

        @dialog.execute_script("window.renderExtensions(#{rows_json});")
        @dialog.execute_script("window.setManagerName(#{name_json});")
        @dialog.execute_script("window.setManagerVersion(#{version_json});")
        @dialog.execute_script("window.setManagerDescription(#{description_json});")
        @dialog.execute_script("window.setManagerUpdateStatus(#{manager_status_json});")
      end

      def show_modal(title, message, type)
        @dialog.execute_script("showModal(#{JSON.generate(title)}, #{JSON.generate(message)}, #{JSON.generate(type)});")
      end

      def html_path
        File.join(__dir__, 'manager.html')
      end
    end
  end
end
