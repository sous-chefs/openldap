# frozen_string_literal: true

openldap_install 'default'

openldap_service 'slapd' do
  basedn 'dc=example,dc=com'
  syncrepl_suffix 'cn=system'
  syncrepl_rootpw 'replica-test'
  rootpw 'password'
  slapd_type 'provider'
  access_rules [
    { 'to' => 'attrs=mail', 'by' => ['self write', 'users read', '* none'] },
  ]
end
