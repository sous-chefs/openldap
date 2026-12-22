# frozen_string_literal: true

openldap_install 'default'

openldap_service 'slapd' do
  basedn 'dc=example,dc=com'
  syncrepl_suffix 'cn=system'
  slapd_replpw 'replica-test'
  rootpw 'password'
  slapd_provider '127.0.0.1'
  syncrepl_port 1389
  slapd_type 'consumer'
end
