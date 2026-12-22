# frozen_string_literal: true

require 'spec_helper'

describe 'openldap_service' do
  step_into :openldap_service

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

  context 'with custom ACLs' do
    platform 'ubuntu', '24.04'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
        access_rules [
          { 'to' => 'attrs=mail', 'by' => ['self write', 'users read', '* none'] },
          { 'to' => 'attrs=telephoneNumber', 'by' => ['users read', '* none'] },
        ]
      end
    end

    it 'preserves target and clause order before the general rule' do
      expect(chef_run).to render_file('/etc/ldap/slapd.conf').with_content { |content|
        expect(content.scan(/^access to (.+)$/).flatten).to eq ['attrs=userPassword,shadowLastChange', 'dn.base="" by * read', 'attrs=mail', 'attrs=telephoneNumber', '*']
        expect(content).to include("access to attrs=mail\n        by self write\n        by users read\n        by * none")
      }
    end
  end

  context 'with an invalid ACL' do
    platform 'ubuntu', '24.04'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
        access_rules [{ 'to' => 'attrs=mail', 'by' => [] }]
      end
    end

    it 'rejects a rule with no by clauses' do
      expect { chef_run }.to raise_error(Chef::Exceptions::ValidationFailed, /expected access rules/)
    end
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
