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

      private

      def register_callbacks
        return if @callbacks_registered

        @dialog.add_action_callback('ready') do |_|
          push_rows
        end

        @dialog.add_action_callback('install_extension') do |_, extension_id|
          begin
            service = UpdateService.new
            result = service.install_extension(extension_id)

            ::UI.messagebox(
              "설치/업데이트 완료\n\n" \
              "#{extension_id}\n\n" \
              "SketchUp을 재시작해야 정상 반영됩니다.\n\n" \
              "결과: #{result.inspect}"
            )

            @dialog.close if @dialog && @dialog.visible?
          rescue StandardError => e
            ::UI.messagebox(
              "설치/업데이트 실패\n\n" \
              "#{extension_id}\n\n" \
              "#{e.class}\n" \
              "#{e.message}\n\n" \
              "#{e.backtrace&.first}"
            )
          end
        end

        @dialog.add_action_callback('uninstall_extension') do |_, extension_id|
          begin
            service = UpdateService.new
            deleted = service.uninstall_extension(extension_id)

            ::UI.messagebox(
              "삭제 완료\n\n" \
              "#{extension_id}\n\n" \
              "삭제된 항목:\n" \
              "#{deleted.join("\n")}\n\n" \
              "SketchUp을 재시작해야 완전히 반영됩니다."
            )

            @dialog.close if @dialog && @dialog.visible?
          rescue StandardError => e
            ::UI.messagebox(
              "삭제 실패\n\n" \
              "#{extension_id}\n\n" \
              "#{e.class}\n" \
              "#{e.message}\n\n" \
              "#{e.backtrace&.first}"
            )
          end
        end

        @dialog.add_action_callback('open_release_note') do |_, extension_id|
          row = @rows.find { |item| item['id'] == extension_id }

          unless row
            ::UI.messagebox("Release note를 찾을 수 없습니다.\n\n#{extension_id}")
            next
          end

          note =
            row['release_note'] ||
            row['release_notes'] ||
            'Release note가 없습니다.'

          if note.is_a?(Array)
            note = note.join("\n")
          end

          ::UI.messagebox(
            "#{row['name']} Release Note\n\n" \
            "#{note}"
          )
        end

        @callbacks_registered = true
      end

      def push_rows
        return unless @dialog && @dialog.visible?

        json = JSON.generate(@rows)
        @dialog.execute_script("window.renderExtensions(#{json});")
      end

      def html_path
        File.join(__dir__, 'manager.html')
      end

    end
  end
end
