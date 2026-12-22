# frozen_string_literal: true

require 'spec_helper'

describe 'openldap_service' do
  step_into :openldap_service

  context 'with a consumer using the main suffix' do
    platform 'ubuntu', '24.04'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
        basedn 'dc=example,dc=com'
        server 'ldap.example.com'
        slapd_type 'consumer'
      end
    end

    it { is_expected.to render_file('/etc/ldap/slapd.conf').with_content('provider=ldap://ldap.example.com:389') }
    it { is_expected.to render_file('/etc/ldap/slapd.conf').with_content('binddn="cn=syncrole,dc=example,dc=com"') }
  end

  context 'with a provider using the main suffix' do
    platform 'ubuntu', '24.04'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
        basedn 'dc=example,dc=com'
        slapd_type 'provider'
      end
    end

    it { is_expected.not_to create_directory('/var/lib/ldap/replication') }
    it { is_expected.to render_file('/etc/ldap/slapd.conf').with_content('by dn="cn=syncrole,dc=example,dc=com" read') }
  end

  context 'with a separate provider suffix and no password' do
    platform 'ubuntu', '24.04'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
        slapd_type 'provider'
        syncrepl_suffix 'cn=system'
      end
    end

    it 'requires a separate replication password' do
      expect { chef_run }.to raise_error(Chef::Exceptions::ValidationFailed, /syncrepl_rootpw is required/)
    end
  end

  context 'on ubuntu 24.04' do
    platform 'ubuntu', '24.04'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
        schemas %w(core.schema cosine.schema nis.schema autofs.schema)
      end
    end

    it { is_expected.to create_template('/etc/default/slapd').with(source: 'default_slapd.erb') }
    it { is_expected.to create_template('/etc/ldap/slapd.conf').with(owner: 'openldap', group: 'openldap') }
    it 'keeps dependent schemas after their prerequisites' do
      expect(chef_run).to render_file('/etc/ldap/slapd.conf').with_content { |content|
        expect(content.scan(%r{^include\s+/etc/ldap/schema/(\S+)$}).flatten).to eq %w(core.schema cosine.schema nis.schema autofs.schema)
      }
    end

    it { is_expected.to enable_service('slapd') }
    it { is_expected.to start_service('slapd') }
    it { is_expected.not_to create_systemd_unit('slapd.service') }
  end

  context 'on almalinux 8' do
    platform 'almalinux', '8'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
      end
    end

    it { is_expected.to create_template('/etc/sysconfig/slapd').with(source: 'sysconfig_slapd.erb') }
    it { is_expected.to create_template('/etc/openldap/slapd.conf').with(owner: 'ldap', group: 'ldap') }
    it { is_expected.to create_systemd_unit('slapd.service') }
    it { is_expected.to enable_service('slapd') }
    it { is_expected.to start_service('slapd') }
  end

  context 'delete on ubuntu 24.04' do
    platform 'ubuntu', '24.04'

    recipe do
      openldap_service 'slapd' do
        action :delete
      end
    end

    it { is_expected.to stop_service('slapd') }
    it { is_expected.to disable_service('slapd') }
    it { is_expected.to delete_file('/etc/ldap/slapd.conf') }
    it { is_expected.to delete_file('/etc/default/slapd') }
  end
end
