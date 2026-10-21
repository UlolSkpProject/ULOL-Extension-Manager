# frozen_string_literal: true
# encoding: UTF-8

require_relative 'seoul_space_toolbar'
require_relative 'update_service'
require_relative 'ui/manager_dialog'

module SeoulSpacePluginsMenu
  desired_groups = %i[tag rm verify indoorgml obj manager].freeze
  if const_defined?(:EXPECTED_GROUPS, false) && const_get(:EXPECTED_GROUPS) != desired_groups
    remove_const(:EXPECTED_GROUPS)
  end
  const_set(:EXPECTED_GROUPS, desired_groups) unless const_defined?(:EXPECTED_GROUPS, false)
  const_set(:FALLBACK_DELAY, 0.25) unless const_defined?(:FALLBACK_DELAY, false)

  @groups ||= {}
  @timer_id = nil unless instance_variable_defined?(:@timer_id)
  @built = false unless instance_variable_defined?(:@built)
  @built_groups ||= if @built
                      @groups.keys.each_with_object({}) { |key, memo| memo[key] = true }
                    else
                      {}
                    end
  @group_registered = false unless instance_variable_defined?(:@group_registered)

  class << self
    def korean?
      return false unless defined?(::Sketchup) && ::Sketchup.respond_to?(:get_locale)

      ::Sketchup.get_locale.to_s.downcase.start_with?('ko')
    end

    def text(english, korean)
      korean? ? korean : english
    end

    # Compatibility for older extensions that still add a group directly.
    def add_group
      target_menu = menu
      target_menu.add_separator if @group_registered
      result = yield(target_menu)
      @group_registered = true
      result
    end

    def register(group, order:, &builder)
      raise ArgumentError, 'menu builder is required' unless builder

      key = group.to_sym
      @groups[key] = {
        order: Integer(order),
        builder: builder
      }

      if @built
        append_group(key)
      elsif ready?
        cancel_timer
        build
      else
        schedule_build
      end
    end

    private

    def menu
      @menu ||= ::UI.menu('Extensions').add_submenu(
        text('SeoulSpace Plugins', 'SeoulSpace 플러그인')
      )
    end

    def ready?
      (EXPECTED_GROUPS - @groups.keys).empty?
    end

    def schedule_build
      return if @built
      return unless ::UI.respond_to?(:start_timer)

      cancel_timer
      @timer_id = ::UI.start_timer(FALLBACK_DELAY, false) do
        @timer_id = nil
        build
      end
    end

    def cancel_timer
      return unless @timer_id

      ::UI.stop_timer(@timer_id)
      @timer_id = nil
    rescue StandardError
      @timer_id = nil
    end

    def build
      return if @built || @groups.empty?

      target_menu = menu
      @built_groups = {}

      @groups.sort_by { |_key, group| group[:order] }.each_with_index do |(key, group), index|
        target_menu.add_separator if index.positive?
        group[:builder].call(target_menu)
        @built_groups[key] = true
      end

      @built = true
    rescue StandardError => e
      puts "[SeoulSpacePluginsMenu] Build failed: #{e.class}: #{e.message}"
    end

    def append_group(key)
      return if @built_groups[key]

      group = @groups[key]
      return unless group

      target_menu = menu
      target_menu.add_separator unless @built_groups.empty?
      group[:builder].call(target_menu)
      @built_groups[key] = true
    rescue StandardError => e
      puts "[SeoulSpacePluginsMenu] Late group append failed (#{key}): #{e.class}: #{e.message}"
    end
  end
end

module ULOL
  module ExtensionManager
    class << self
      def show_dialog
        ManagerDialog.show
      rescue StandardError => e
        ::UI.messagebox(
          "#{EXTENSION_NAME} 실행 실패\n\n" \
          "#{e.class}\n" \
          "#{e.message}"
        )
      end

      def register_ui
        unless @command
          @command = ::UI::Command.new(EXTENSION_NAME) { show_dialog }
          @command.menu_text = EXTENSION_NAME
          @command.tooltip = EXTENSION_NAME
          @command.status_bar_text = EXTENSION_DESCRIPTION

          icon_path = File.join(__dir__, 'icons', 'extension_manager.svg')
          if File.file?(icon_path)
            @command.small_icon = icon_path
            @command.large_icon = icon_path
          end
        end

        SeoulSpacePluginsMenu.register(:manager, order: 60) do |menu|
          menu.add_item(@command)
        end
        SeoulSpaceToolbar.register(:manager, order: 60, items: [@command])

        unless @manager_initialization_scheduled
          ::UI.start_timer(0.5, false) { initialize_extensions }
          @manager_initialization_scheduled = true
        end
      end

      def initialize_extensions
        UpdateService.ensure_manager_install_metadata(EXTENSION_VERSION)
        online_mode = UpdateService.catalog_mode == 'online'
        remotes = online_mode ? UpdateService.try_manifest_extensions : nil

        if online_mode && remotes.nil?
          UpdateService.set_catalog_mode('offline')
        end

        if remotes && UpdateService.auto_update_manager_if_needed(EXTENSION_VERSION, remotes)
          return if reload_after_manager_update
        end

        UpdateService.initialize_managed_extensions(remotes: remotes)

        if UpdateService.migration_restart_required?
          ::UI.messagebox(
            "SeoulSpace Extension의 설치 위치가 변경되었습니다.\n" \
            "변경 사항을 정상적으로 적용하려면 SketchUp을 재시작해 주세요."
          )
        elsif remotes
          ManagerDialog.show_if_update_available
        end
      rescue StandardError, ScriptError => e
        warn "[SeoulSpace-Extension-Manager] Initialization failed: #{e.class}: #{e.message}"
      end

      def reload_after_manager_update
        loader_path = File.expand_path('../ulol_extension_manager.rb', __dir__)
        Kernel.load(loader_path)
        ULOL::ExtensionManager.reload_runtime!
        true
      rescue StandardError, ScriptError => e
        warn "[SeoulSpace-Extension-Manager] Runtime reload failed: #{e.class}: #{e.message}"
        false
      end
    end
  end
end

ULOL::ExtensionManager.register_ui
