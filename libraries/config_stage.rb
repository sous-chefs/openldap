# frozen_string_literal: true

require 'tmpdir'
require 'fileutils'

module Openldap
  module Cookbook
    class ConfigStage
      def initialize(directory, user, group)
        @directory = directory
        @config = File.join(File.dirname(directory), 'slapd.conf')
        @user = user
        @group = group
      end

      # Chef calls this verifier only when the template content changes.
      def verify(candidate)
        if File.symlink?(@directory)
          raise Chef::Exceptions::ValidationFailed, 'slapd.d must be a local directory, not a symbolic link'
        end

        @work = Dir.mktmpdir('.slapd-', File.dirname(@directory))
        FileUtils.chown(nil, @group, @work)
        File.chmod(0710, @work)
        source = File.join(@work, 'slapd.conf')
        FileUtils.cp(candidate, source)
        FileUtils.chown(nil, @group, source)
        File.chmod(0640, source)

        if File.directory?(@directory)
          @converted = File.join(@work, 'slapd.d')
          Dir.mkdir(@converted, 0700)
          FileUtils.chown(@user, @group, @converted)
          # Database zero allows conversion before the first MDB exists.
          check('-n', '0', '-f', source, '-F', @converted)
          unless File.file?(File.join(@converted, 'cn=config.ldif'))
            raise Chef::Exceptions::ValidationFailed, 'slaptest did not generate cn=config.ldif'
          end
          @backup = File.join(@work, 'slapd.conf.previous')
          FileUtils.cp(@config, @backup, preserve: true) if File.exist?(@config)
        else
          check('-u', '-f', source)
        end
        true
      end

      def changed?
        !@work.nil?
      end

      def activate
        return unless @converted

        previous = File.join(@work, 'previous')
        begin
          File.rename(@directory, previous)
          File.rename(@converted, @directory)
        rescue SystemCallError
          # Chef has already deployed the verified template at this point.
          @keep_backup = true
          File.rename(previous, @directory) if File.exist?(previous)
          File.exist?(@backup) ? File.rename(@backup, @config) : File.unlink(@config)
          @keep_backup = false
          raise
        end
      end

      def cleanup
        FileUtils.remove_entry_secure(@work) if @work && !@keep_backup
      end

      private

      def check(*args)
        command = Mixlib::ShellOut.new('slaptest', *args, user: @user, group: @group)
        command.run_command
        return if command.exitstatus == 0

        raise Chef::Exceptions::ValidationFailed, 'slaptest rejected the proposed OpenLDAP configuration'
      end
    end
  end
end
