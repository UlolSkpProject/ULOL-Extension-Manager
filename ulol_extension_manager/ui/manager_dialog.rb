# encoding: UTF-8

require 'json'

module ULOL
  module ExtensionManager
    class ManagerDialog
      set_constant = lambda do |name, value|
        remove_const(name) if const_defined?(name, false)
        const_set(name, value)
      end

      set_constant.call(:WIDTH, 740)
      set_constant.call(:HEIGHT, 520)
      set_constant.call(
        :USER_MANUAL_URL,
        "#{UpdateService::RAW_REPOSITORY_URL}/manual/SeoulSpace_Tools_User_Manual.pdf".freeze
      )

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
        @catalog_mode = nil
        @online_available = false
        @online_remotes = nil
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
          min_width: WIDTH,
          max_width: WIDTH,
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

        @dialog.add_action_callback('install_extension') do |_ctx, id, mode, source|
          install_extension(id, mode, source)
        end

        @dialog.add_action_callback('uninstall_extension') do |_ctx, extension_id|
          uninstall_extension(extension_id)
        end

        @dialog.add_action_callback('set_extension_autoload') do |_ctx, extension_id, enabled|
          set_extension_autoload(extension_id, enabled)
        end

        @dialog.add_action_callback('load_extension') do |_ctx, extension_id|
          run_extension(extension_id)
        end

        @dialog.add_action_callback('open_user_manual') do |_|
          ::UI.openURL("#{USER_MANUAL_URL}?v=#{Time.now.to_i}")
        end

        @dialog.add_action_callback('select_offline_folder') do |_|
          select_offline_folder
        end

        @dialog.add_action_callback('set_catalog_mode') do |_ctx, mode|
          set_catalog_mode(mode)
        end

        @dialog.add_action_callback('update_manager') do |_ctx|
          update_manager
        end

        @callbacks_registered = true
      end

      def install_extension(id, mode, source)
        offline = source == 'offline'
        if offline
          UpdateService.install_offline_extension(id)
        else
          UpdateService.install_extension(id)
        end

        if mode == 'update'
          refresh_rows(check_online: !offline)
          push_rows
          show_modal('업데이트 완료', "#{id}\n\nExtension 상태를 확인해 변경 사항을 적용하세요.", 'success')
          return
        end

        UpdateService.set_autoload(id, true)
        UpdateService.load_extension(id, check_updates: !offline)

        refresh_rows(check_online: !offline)
        push_rows
        show_modal('설치 완료', "#{id}\n\n자동 로드가 활성화되었고 Extension을 실행했습니다.", 'success')
      rescue StandardError, ScriptError => e
        refresh_rows(check_online: !offline)
        push_rows
        show_modal('설치/업데이트 실패', "#{id}\n\n#{e.class}\n#{e.message}", 'error')
      end

      def uninstall_extension(extension_id)
        deleted = UpdateService.uninstall_extension(extension_id)
        refresh_current_mode
        push_rows

        message = "#{extension_id}\n\n삭제된 항목:\n#{deleted.join("\n")}\n\nSketchUp을 재시작해야 완전히 반영됩니다."
        show_modal('삭제 완료', message, 'warning')
      rescue StandardError => e
        show_modal('삭제 실패', "#{extension_id}\n\n#{e.class}\n#{e.message}\n\n#{e.backtrace&.first}", 'error')
      end

      def set_extension_autoload(extension_id, enabled)
        UpdateService.set_autoload(extension_id, enabled)
        refresh_current_mode
        push_rows
      rescue StandardError => e
        show_modal('Load automatically 설정 실패', "#{extension_id}\n\n#{e.class}\n#{e.message}", 'error')
      end

      def run_extension(extension_id)
        UpdateService.load_extension(extension_id, check_updates: @catalog_mode != 'offline')

        refresh_current_mode
        push_rows
        show_modal('Load 완료', extension_id, 'success')
      rescue StandardError, ScriptError => e
        refresh_current_mode
        push_rows
        show_modal('Extension 실행 실패', "#{extension_id}\n\n#{e.class}\n#{e.message}", 'error')
      end

      def update_manager
        UpdateService.install_extension(UpdateService::MANAGER_EXTENSION_ID)
        refresh_rows
        push_rows

        show_modal('업데이트 완료', "#{ULOL::ExtensionManager::EXTENSION_NAME}\n\nSketchUp을 재시작해야 정상 반영됩니다.", 'warning')
      rescue StandardError => e
        show_modal('업데이트 실패', "#{ULOL::ExtensionManager::EXTENSION_NAME}\n\n#{e.class}\n#{e.message}", 'error')
      end

      def select_offline_folder
        options = { title: 'Select Offline Extension Folder' }
        current_folder = UpdateService.offline_folder
        options[:directory] = current_folder if current_folder

        folder = ::UI.select_directory(options)
        return unless folder

        UpdateService.set_offline_folder(folder)
        UpdateService.set_catalog_mode('offline')
        @catalog_mode = 'offline'
        packages, errors = UpdateService.scan_offline_packages(folder)
        refresh_rows(check_online: false)
        push_rows

        lines = [folder, '', "사용 가능한 RBZ: #{packages.length}"]
        unless errors.empty?
          lines << "무시된 RBZ: #{errors.length}"
          lines << ''
          lines.concat(errors.first(8))
          lines << "... 외 #{errors.length - 8}개" if errors.length > 8
        end

        type = packages.empty? ? 'warning' : (errors.empty? ? 'success' : 'warning')
        show_modal('Offline Extension Folder', lines.join("\n"), type)
      rescue StandardError, ScriptError => e
        show_modal('Offline Folder 오류', "#{e.class}\n#{e.message}", 'error')
      end

      def set_catalog_mode(mode)
        requested_mode = mode.to_s
        if requested_mode == 'online' && !@online_available
          push_catalog_mode
          show_modal('Online 연결 불가', '온라인 저장소에 연결할 수 없어 Offline 모드로 고정되었습니다.', 'warning')
          return
        end

        @catalog_mode = UpdateService.set_catalog_mode(requested_mode)
        refresh_rows(check_online: requested_mode == 'online')
        push_rows
      rescue StandardError, ScriptError => e
        push_catalog_mode
        show_modal('모드 변경 실패', "#{e.class}\n#{e.message}", 'error')
      end

      def refresh_rows(check_online: true)
        @catalog_mode ||= UpdateService.catalog_mode
        if check_online
          @online_remotes = UpdateService.try_manifest_extensions
          @online_available = !@online_remotes.nil?

          unless @online_available
            @catalog_mode = UpdateService.set_catalog_mode('offline')
          end
        end

        @rows =
          if @catalog_mode == 'online'
            remotes = UpdateService.visible_extensions(@online_remotes).map do |remote|
              remote.merge('source' => 'online')
            end
            UpdateService.build_status(remotes)
          else
            UpdateService.build_offline_status
          end
      end

      def refresh_current_mode
        refresh_rows(check_online: @catalog_mode != 'offline')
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
        manager_status_json = JSON.generate(safe_manager_update_status)

        @dialog.execute_script("window.renderExtensions(#{rows_json});")
        @dialog.execute_script("window.setManagerName(#{name_json});")
        @dialog.execute_script("window.setManagerVersion(#{version_json});")
        @dialog.execute_script("window.setManagerDescription(#{description_json});")
        @dialog.execute_script("window.setManagerUpdateStatus(#{manager_status_json});")
        push_catalog_mode
      end

      def push_catalog_mode
        return unless @dialog && @dialog.visible?

        mode_json = JSON.generate(@catalog_mode || 'offline')
        available_json = JSON.generate(@online_available == true)
        @dialog.execute_script("window.setCatalogModeState(#{mode_json}, #{available_json});")
      end

      def safe_manager_update_status
        return nil unless @catalog_mode == 'online' && @online_available && @online_remotes

        remote = UpdateService.manager_remote(@online_remotes)
        return nil unless remote

        remote_version = remote['version']
        {
          'id' => UpdateService::MANAGER_EXTENSION_ID,
          'name' => remote['name'],
          'current_version' => ULOL::ExtensionManager::EXTENSION_VERSION,
          'latest_version' => remote_version,
          'update_available' => Gem::Version.new(remote_version) >
            Gem::Version.new(ULOL::ExtensionManager::EXTENSION_VERSION)
        }
      rescue StandardError, ScriptError => e
        warn "[SeoulSpace-Extension-Manager] Manager update status unavailable: #{e.class}: #{e.message}"
        nil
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
