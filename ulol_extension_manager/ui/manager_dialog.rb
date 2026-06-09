# encoding: UTF-8

require 'json'

module ULOL
  module ExtensionManager
    class ManagerDialog
      
      WIDTH = 720
      HEIGHT = 480

      def initialize(rows)
        @rows = rows
      end

      def show
        @dialog ||= ::UI::HtmlDialog.new(
          dialog_title: 'ULOL Extension Manager',
          preferences_key: 'ULOL_ExtensionManager',
          scrollable: true,
          resizable: true,
          width: WIDTH,
          height: HEIGHT,
          style: ::UI::HtmlDialog::STYLE_DIALOG
        )

        register_callbacks
        @dialog.set_file(html_path)
        @dialog.show

        push_rows
      end

      def self.show_if_update_available
        begin
          if UpdateService.any_update_available?(ULOL::ExtensionManager::EXTENSION_VERSION)
            show
          end
        rescue StandardError => e
          puts "[ULOL Extension Manager] #{e.class}: #{e.message}"
        end
      end

      private

      def register_callbacks
        return if @callbacks_registered

        @dialog.add_action_callback('ready') do |_|
          push_rows
        end

        @dialog.add_action_callback('install_extension') do |_ctx, id, mode|
          begin
            UpdateService.install_extension(id)
        
            @rows = UpdateService.build_status
            push_rows
        
            if mode == 'update'
              @dialog.execute_script(
                "showModal(
                  '업데이트 완료',
                  #{JSON.generate("#{id}\n\nSketchUp을 재시작해야 정상 반영됩니다.")},
                  'warning'
                );"
              )
            else
              @dialog.execute_script(
                "showModal(
                  '설치 완료',
                  #{JSON.generate(id)},
                  'success'
                );"
              )
            end
          rescue StandardError => e
            message = "#{id}\n\n#{e.class}\n#{e.message}"

            @dialog.execute_script(
              "showModal(
                '설치/업데이트 실패',
                #{JSON.generate(message)},
                'error'
              );"
            )
          end
        end

        @dialog.add_action_callback('uninstall_extension') do |_, extension_id|
          begin
            deleted = UpdateService.uninstall_extension(extension_id)

            @rows = UpdateService.build_status
            push_rows
            
            @dialog.execute_script(
              "showModal('삭제 완료', #{JSON.generate(
                "#{extension_id}\n\n삭제된 항목:\n#{deleted.join("\n")}\n\nSketchUp을 재시작해야 완전히 반영됩니다."
              )}, 'warning');"
            )
            
          rescue StandardError => e
            @dialog.execute_script(
              "showModal('삭제 실패', #{JSON.generate(
                "#{extension_id}\n\n#{e.class}\n#{e.message}\n\n#{e.backtrace&.first}"
              )}, 'error');"
            )
          end
        end

        @dialog.add_action_callback('open_release_note') do |_, extension_id|
          row = @rows.find { |item| item['id'] == extension_id }

          unless row
            @dialog.execute_script(
              "showModal('Release Note', #{JSON.generate(
                "Release note를 찾을 수 없습니다.\n\n#{extension_id}"
              )}, 'warning');"
            )
            next
          end

          note =
            row['release_note'] ||
            row['release_notes'] ||
            'Release note가 없습니다.'

          if note.is_a?(Array)
            note = note.join("\n")
          end

          @dialog.execute_script(
            "showModal(#{JSON.generate("#{row['name']} Release Note")}, #{JSON.generate(note)}, 'info');"
          )
        end

        @dialog.add_action_callback('open_developer_page') do |_|
          ::UI.openURL(
            'https://u-lo-l.notion.site/358be883973b80adbad4ffbaf81895e9?v=358be883973b808e84dc000cef3054ba&pvs=143'
          )
        end

        @dialog.add_action_callback('update_manager') do |_ctx|
          begin
            UpdateService.install_extension('ulol_extension_manager')
        
            @rows = UpdateService.build_status
            push_rows
        
            @dialog.execute_script(
              "showModal('업데이트 완료', #{JSON.generate(
                "ULOL Extension Manager\n\nSketchUp을 재시작해야 정상 반영됩니다."
              )}, 'warning');"
            )
        
          rescue StandardError => e
            message =
              "ULOL Extension Manager\n\n#{e.class}\n#{e.message}"
        
            @dialog.execute_script(
              "showModal('업데이트 실패', #{JSON.generate(message)}, 'error');"
            )
          end
        end

        @callbacks_registered = true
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

      def html_path
        File.join(__dir__, 'manager.html')
      end

    end
  end
end
