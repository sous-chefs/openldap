# frozen_string_literal: true

provides :openldap_service
unified_mode true

include Openldap::Cookbook::Helpers

property :service_name, String, name_property: true
property :basedn, String, default: lazy { openldap_default_basedn }
property :cn, String, default: 'admin'
property :admin_cn, String, default: 'administrators'
property :server, String, default: lazy { openldap_default_server }
property :rootpw, [String, nil], sensitive: true
property :loglevel, String, default: 'sync config'
property :modules, Array, default: lazy { openldap_default_modules }
property :database, String, default: lazy { openldap_default_database }
property :accesslog_suffix, String, regex: /\A[^\r\n]*\S[^\r\n]*\z/
property :accesslog_operations, String, regex: /\A[^\r\n]*\S[^\r\n]*\z/, default: 'writes'
property :accesslog_success, [true, false], default: true
property :accesslog_purge, String, regex: /\A[^\r\n]*\S[^\r\n]*\z/, default: '07+00:00 01+00:00'
property :dbconfig, Hash, default: {
  'set_cachesize' => '0 31457280 0',
  'set_lk_max_objects' => '1500',
  'set_lk_max_locks' => '1500',
  'set_lk_max_lockers' => '1500',
}
property :schemas, Array, default: %w(core.schema cosine.schema nis.schema inetorgperson.schema)
property :indexes, Array, default: [
  'default pres,eq,approx,sub',
  'objectClass eq',
  'cn,ou,sn,uid,l,mail,gecos,memberUid,description',
  'loginShell,homeDirectory pres,eq,approx',
  'uidNumber,gidNumber pres,eq',
]
property :access_rules, Array, default: [], callbacks: {
  'expected access rules with a target and at least one by clause' => lambda do |rules|
    rules.all? do |rule|
      rule.is_a?(Hash) && rule['by'].is_a?(Array) && !rule['by'].empty? &&
        [rule['to'], *rule['by']].all? { |part| part.is_a?(String) && !part.strip.empty? && !part.match?(/[\r\n]/) }
    end
  end,
}
property :user_attrs, String, default: 'userPassword,shadowLastChange'
property :ldaps_enabled, [true, false], default: false
property :tls_enabled, [true, false], default: false
property :tls_cert, [String, nil]
property :tls_key, [String, nil]
property :tls_cafile, [String, nil]
property :tls_ciphersuite, [String, nil]
property :slapd_type, [String, nil], equal_to: [nil, 'provider', 'consumer']
property :slapd_provider, [String, nil]
property :slapd_replpw, [String, nil], sensitive: true
property :slapd_rid, [String, Integer], default: 102
property :syncrepl_uri, String, default: 'ldap'
property :syncrepl_port, [String, Integer], default: '389'
property :syncrepl_cn, String, default: 'cn=syncrole'
property :syncrepl_suffix, String, regex: /\A[^\r\n]*\S[^\r\n]*\z/
property :syncrepl_rootpw, String, sensitive: true, regex: /\A[^\r\n]*\S[^\r\n]*\z/
property :syncrepl_provider_config, Hash, default: {
  'overlay' => 'syncprov',
  'syncprov-checkpoint' => '100 10',
  'syncprov-sessionlog' => '100',
}
property :syncrepl_consumer_config, Hash, default: {
  'type' => 'refreshAndPersist',
  'interval' => '01:00:00:00',
  'searchbase' => nil,
  'filter' => '"(objectClass=*)"',
  'scope' => 'sub',
  'schemachecking' => 'off',
  'bindmethod' => 'simple',
  'binddn' => nil,
  'starttls' => 'no',
  'credentials' => nil,
}
property :server_config_hash, Hash, default: { 'sizelimit' => 500 }

action_class do
  include Openldap::Cookbook::Helpers

  def validate_suffixes!
    suffixes = { basedn: new_resource.basedn, accesslog_suffix: new_resource.accesslog_suffix }
    if new_resource.slapd_type == 'provider' && new_resource.syncrepl_suffix
      unless new_resource.syncrepl_rootpw
        raise Chef::Exceptions::ValidationFailed, 'syncrepl_rootpw is required for a separate replication database'
      end
      suffixes[:syncrepl_suffix] = new_resource.syncrepl_suffix
    end

    # Keep escaped commas inside their RDN when normalising separators.
    parts = suffixes.compact.transform_values do |dn|
      dn.scan(/(?:\\.|[^,\\])+/).map { |rdn| rdn.strip.downcase.sub(/\s*=\s*/, '=') }
    end
    parts.keys.combination(2) do |left, right|
      next unless parts[left] == parts[right]

      raise Chef::Exceptions::ValidationFailed, "#{right} must differ from #{left}"
    end
  end

  def template_config
    replication_dn = "#{new_resource.syncrepl_cn},#{new_resource.syncrepl_suffix || new_resource.basedn}"
    consumer_config = new_resource.syncrepl_consumer_config.dup
    consumer_config['searchbase'] ||= "\"#{new_resource.basedn}\""
    consumer_config['binddn'] ||= "\"#{replication_dn}\""
    consumer_config['credentials'] ||= "\"#{new_resource.slapd_replpw}\""

    {
      basedn: new_resource.basedn,
      cn: new_resource.cn,
      admin_cn: new_resource.admin_cn,
      server: new_resource.server,
      rootpw: new_resource.rootpw,
      loglevel: new_resource.loglevel,
      modules: new_resource.modules,
      database: new_resource.database,
      accesslog_suffix: new_resource.accesslog_suffix,
      accesslog_operations: new_resource.accesslog_operations,
      accesslog_success: new_resource.accesslog_success,
      accesslog_purge: new_resource.accesslog_purge,
      dbconfig: new_resource.dbconfig,
      schemas: new_resource.schemas,
      indexes: new_resource.indexes,
      access_rules: new_resource.access_rules,
      user_attrs: new_resource.user_attrs,
      ldaps_enabled: new_resource.ldaps_enabled,
      tls_enabled: new_resource.tls_enabled,
      tls_cert: new_resource.tls_cert,
      tls_key: new_resource.tls_key,
      tls_cafile: new_resource.tls_cafile,
      tls_ciphersuite: new_resource.tls_ciphersuite,
      slapd_type: new_resource.slapd_type,
      slapd_provider: new_resource.slapd_provider,
      slapd_rid: new_resource.slapd_rid,
      syncrepl_uri: new_resource.syncrepl_uri,
      syncrepl_port: new_resource.syncrepl_port,
      syncrepl_cn: new_resource.syncrepl_cn,
      replication_dn: replication_dn,
      syncrepl_suffix: new_resource.syncrepl_suffix,
      syncrepl_rootpw: new_resource.syncrepl_rootpw,
      syncrepl_provider_config: new_resource.syncrepl_provider_config,
      syncrepl_consumer_config: consumer_config,
      server_config_hash: new_resource.server_config_hash,
    }
  end
end

action :create do
  validate_suffixes!

  if new_resource.accesslog_suffix
    directory "#{openldap_db_dir}/accesslog" do
      owner openldap_system_acct
      group openldap_system_group
      mode '0700'
    end
  end

  if new_resource.syncrepl_suffix && new_resource.slapd_type == 'provider'
    directory "#{openldap_db_dir}/replication" do
      owner openldap_system_acct
      group openldap_system_group
      mode '0700'
    end
  end

  # On Leap, slaptest checks the PID path before the service start script creates it.
  if platform_family?('suse')
    directory openldap_run_dir do
      owner openldap_system_acct
      group openldap_system_group
      mode '0755'
      not_if { ::File.directory?(openldap_run_dir) }
    end
  end

  stage = Openldap::Cookbook::ConfigStage.new(openldap_slapd_d_dir, openldap_system_acct, openldap_system_group)
  begin
    template "#{openldap_dir}/slapd.conf" do
      cookbook 'openldap'
      source 'slapd.conf.erb'
      variables(
        config: template_config,
        paths: {
          dir: openldap_dir,
          run_dir: openldap_run_dir,
          db_dir: openldap_db_dir,
          module_dir: openldap_module_dir,
        }
      )
      mode '0640'
      owner openldap_system_acct
      group openldap_system_group
      sensitive true
      verify { |candidate| stage.verify(candidate) }
    end

    ruby_block "activate #{new_resource.service_name} config" do
      block { stage.activate }
      only_if { stage.changed? }
      notifies :restart, "service[#{new_resource.service_name}]"
    end
  ensure
    stage.cleanup
  end

  template openldap_defaults_path do
    cookbook 'openldap'
    source openldap_defaults_template
    variables(config: template_config)
    notifies :restart, "service[#{new_resource.service_name}]"
  end

  systemd_unit "#{new_resource.service_name}.service" do
    content openldap_systemd_unit_content
    action :create
  end if openldap_systemd_unit_required?

  service new_resource.service_name do
    action [:enable, :start]
  end
end

action :delete do
  service new_resource.service_name do
    action [:stop, :disable]
  end

  systemd_unit "#{new_resource.service_name}.service" do
    action :delete
  end if openldap_systemd_unit_required?

  file "#{openldap_dir}/slapd.conf" do
    action :delete
  end

  file openldap_defaults_path do
    action :delete
  end
end
