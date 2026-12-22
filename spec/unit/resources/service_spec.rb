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

  context 'on openSUSE Leap 15' do
    platform 'opensuse', '15.6'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
      end
    end

    it 'prepares the PID directory before validating the configuration' do
      expect(chef_run).to create_directory('/run/slapd').with(owner: 'ldap', group: 'ldap', mode: '0755')
      resources = chef_run.resource_collection.to_a
      expect(resources.index(chef_run.directory('/run/slapd'))).to be < resources.index(chef_run.template('/etc/openldap/slapd.conf'))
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

  ['CN=Audit, DC = internal', 'DC=example,dc=com'].each do |suffix|
    context "with overlapping provider suffix #{suffix}" do
      platform 'ubuntu', '24.04'

      recipe do
        openldap_service 'slapd' do
          rootpw 'password'
          basedn 'dc=example,dc=com'
          slapd_type 'provider'
          accesslog_suffix 'cn=audit,dc=internal'
          syncrepl_suffix suffix
          syncrepl_rootpw 'test'
        end
      end

      it 'rejects duplicate naming contexts' do
        expect { chef_run }.to raise_error(Chef::Exceptions::ValidationFailed, /syncrepl_suffix must differ/)
      end
    end
  end

  context 'with separate provider and accesslog suffixes' do
    platform 'ubuntu', '24.04'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
        basedn 'dc=example,dc=com'
        slapd_type 'provider'
        accesslog_suffix 'cn=audit\\,dc=example,dc=com'
        syncrepl_suffix 'cn=system,dc=com'
        syncrepl_rootpw 'test'
      end
    end

    it { is_expected.to create_directory('/var/lib/ldap/replication') }
    it { is_expected.to create_directory('/var/lib/ldap/accesslog') }
  end

  context 'with a duplicate accesslog suffix' do
    platform 'ubuntu', '24.04'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
        basedn 'dc=example,dc=com'
        accesslog_suffix 'DC=example, dc=com'
      end
    end

    it 'rejects the conflicting database' do
      expect { chef_run }.to raise_error(Chef::Exceptions::ValidationFailed, /accesslog_suffix must differ/)
    end
  end

  context 'with access logging' do
    platform 'ubuntu', '24.04'

    recipe do
      openldap_service 'slapd' do
        rootpw 'password'
        basedn 'dc=example,dc=com'
        accesslog_suffix 'cn=audit'
        accesslog_operations 'reads'
        accesslog_success false
        accesslog_purge '02+00:00 00:30'
      end
    end

    it { is_expected.to create_directory('/var/lib/ldap/accesslog').with(mode: '0700', owner: 'openldap') }
    it 'keeps the accesslog overlay on the main database' do
      expect(chef_run).to render_file('/etc/ldap/slapd.conf').with_content { |content|
        expect(content).to match(/moduleload +accesslog.*suffix +"cn=audit".*access to \* by \* none.*database +mdb.*suffix +"dc=example,dc=com".*overlay accesslog/m)
        expect(content).to include("logdb \"cn=audit\"\nlogops reads\nlogsuccess FALSE\nlogpurge 02+00:00 00:30")
      }
    end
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
