# openldap Cookbook

[![Cookbook Version](https://img.shields.io/cookbook/v/openldap.svg)](https://supermarket.chef.io/cookbooks/openldap)
[![CI State](https://github.com/sous-chefs/openldap/workflows/ci/badge.svg)](https://github.com/sous-chefs/openldap/actions?query=workflow%3Aci)
[![OpenCollective](https://opencollective.com/sous-chefs/backers/badge.svg)](#backers)
[![OpenCollective](https://opencollective.com/sous-chefs/sponsors/badge.svg)](#sponsors)
[![License](https://img.shields.io/badge/License-Apache%202.0-green.svg)](https://opensource.org/licenses/Apache-2.0)

Configures a server to be an OpenLDAP provider or replication consumer with custom resources. It does not set up LDAP auth clients as there are several ways to do this. We recommend looking at the [sssd_ldap cookbook](https://github.com/chef-cookbooks/sssd_ldap).

## Maintainers

This cookbook is maintained by the Sous Chefs. The Sous Chefs are a community of Chef cookbook maintainers working together to maintain important cookbooks. If you’d like to know more please visit [sous-chefs.org](https://sous-chefs.org/) or come chat with us on the Chef Community Slack in [#sous-chefs](https://chefcommunity.slack.com/messages/C2V7B88SF).

## Requirements

### Platforms

- Ubuntu 22.04+
- Debian 12+
- RHEL-family 8 *NOTE: RHEL 8 [removed support](https://www.redhat.com/en/blog/preparing-identity-management-red-hat-enterprise-linux-8) for openldap. We provide support via a repository provided by the [OSUOSL](https://osuosl.org).*
- Amazon Linux 2023
- Fedora
- openSUSE Leap

### Chef

- Chef 15.3+

### Cookbooks

- dpkg_autostart

## Migration

This cookbook no longer ships recipes or attributes. See [migration.md](migration.md) for the breaking change from `openldap::default` and `node['openldap']` attributes to custom resources.

## Server configuration

Chef manages the static `slapd.conf` file. On Debian and Ubuntu,
`/etc/default/slapd` points to `/etc/ldap/slapd.conf`. A generated
`slapd.d` directory may also exist. Make changes through
`openldap_service` because Chef can overwrite online `cn=config` edits
when it rebuilds that directory.

Chef checks changes to `slapd.conf` with `slaptest` before replacing
the active file. Where `slapd.d` exists, Chef converts the candidate
in a temporary directory first. Failed validation leaves the existing
configuration and running service in place. Activation uses directory
renames within the parent filesystem. Keep `slapd.d` as a regular
directory. Symbolic links and separate mount points are unsupported.

## Resource Properties

This is not an exhaustive list of properties as most are directly comparable to their OpenLDAP equivalents.

### Required

- `rootpw`

This should be a password hash generated from slappasswd. The default slappasswd command will generate a salted SHA1 hash:

```shell
$ slappasswd -s "secretsauce"
{SSHA}6BjlvtSbVCL88li8IorkqMSofkLio58/
```

Set this property from a wrapper cookbook or data bag value. OpenLDAP will fail to start if this is not set.

### Install/Upgrade

- `package_action` - The action to be taken for all packages in the install resource. Defaults to `:install`, but can also be set to `:upgrade`.

### General configuration

- `schemas` - Array of LDAP schema file names in load order. List prerequisites before dependent schemas.
- `modules` - Array of slapd modules names to load
- `indexes` - Array of indexes to use
- `admin_cn` - Admin CN name `administrators` (default)
- `user_attrs` - User access attributes `userPassword,shadowLastChange` (default)

### Access logging

Set `accesslog_suffix` to a separate naming context such as `cn=accesslog`
to enable the accesslog overlay. The primary, accesslog and provider
replication databases must each have a distinct suffix. The default is disabled. The cookbook
uses a dedicated MDB database in `/var/lib/ldap/accesslog` and denies
LDAP clients access to the log. Use `slapcat -b cn=accesslog` locally
to inspect it. Treat these records as sensitive.

- `accesslog_operations` selects operations to record (default `writes`).
- `accesslog_success` records successful operations only when true (default).
- `accesslog_purge` sets retention and purge interval (default `07+00:00 01+00:00`).

### TLS/SSL

If `ldaps_enabled` or `tls_enabled` are set, then `tls_cert` and `tls_key` must also be set and the files must exist prior to execution. Depending on the certificates, `tls_cafile` may also need to be set. See the test cookbook for an example.

- `ldaps_enabled` - listen on LDAPS (636) true | false (default)
- `tls_enabled` - true | false (default)
- `tls_cert` - full path to your SSL certificate
- `tls_key` - full path to your SSL key
- `tls_cafile` - full path to your CA certificate (or intermediate authorities), if needed.
- `tls_ciphersuite` - OpenSSL cipher suite specification to use, defaults to none (use system default)

### Custom access rules

`access_rules` is an ordered array of hashes with string keys. Each
`to` target has an ordered list of `by` clauses. The list defaults to
empty. Rules follow the built-in password and root DSE rules and precede
the general read rule. Include any required admin and replication access
in matching rules because OpenLDAP stops on the first match by default.

```ruby
openldap_service 'slapd' do
  basedn 'dc=example,dc=com'
  rootpw node['ldap']['password_hash']
  access_rules [
    { 'to' => 'attrs=mail', 'by' => ['self write', 'users read', '* none'] },
    { 'to' => 'attrs=telephoneNumber', 'by' => ['users read', '* none'] },
  ]
end
```

### Replication

Attributes related to replication (syncrepl). Only used if a provider or consumer.

- `slapd_type` - `'provider' | 'consumer'`, default is `nil`
- `slapd_provider` - hostname of slapd provider
- `slapd_replpw` - replication password
- `slapd_rid` - unique integer ID, required if type is consumer
- `syncrepl_uri` - `ldap (default) | ldaps`
- `syncrepl_port` - `'389 (default) | 636'`
- `syncrepl_cn` - the CN (only) of the user to use as binddn as consumer

#### Bootstrap before importing directory data

To replicate an empty directory, set `syncrepl_suffix 'cn=system'` on
the provider and consumer. Use a separate naming context outside the
primary suffix. On the provider set `syncrepl_rootpw` to a password hash
generated with `slappasswd`. Supply the corresponding password through
`slapd_replpw` on the consumer. Protect replication with TLS.

The provider uses a private LDIF database in `/var/lib/ldap/replication`.
Its root DN (by default `cn=syncrole,cn=system` in this example) can bind
before any data is imported. The primary database grants this DN the
same read access as the usual replication account. The consumer still
searches the primary suffix. Without `syncrepl_suffix`, the replication
account stays under `basedn`.

The following syncrepl values are set by default, others can be added by setting the appropriate key value
pair in `syncrepl_*_config` (See the OpenLDAP Adminstrator Guide):

- `syncrepl_provider_config['overlay']` - defaults to `syncprov`
- `syncrepl_provider_config['syncprov-checkpoint']` - defaults to `100 10`
- `syncrepl_provider_config['syncprov-sessionlog']` - defaults to `100`
- `syncrepl_consumer_config['type']` - defaults to `refreshAndPersist`
- `syncrepl_consumer_config['interval']` - interval for the sync. Defaults to 1 day
- `syncrepl_consumer_config['searchbase']` - calculated from `basedn`
- `syncrepl_consumer_config['filter']` - search filter to use in the replication
- `syncrepl_consumer_config['scope']` - defaults to `sub`
- `syncrepl_consumer_config['schemachecking']` - defaults to `off`
- `syncrepl_consumer_config['bindmethod']` - defaults to `simple`
- `syncrepl_consumer_config['binddn']` - calculated from `syncrepl_cn` and `basedn`
- `syncrepl_consumer_config['starttls']` - `yes | no (default)`
- `syncrepl_consumer_config['credentials']` - defaults to `slapd_replpw`

## Resources

- [openldap_install](https://github.com/sous-chefs/openldap/blob/master/documentation/openldap_install.md)
- [openldap_service](https://github.com/sous-chefs/openldap/blob/master/documentation/openldap_service.md)

## Contributors

This project exists thanks to all the people who [contribute.](https://opencollective.com/sous-chefs/contributors.svg?width=890&button=false)

### Backers

Thank you to all our backers!

![https://opencollective.com/sous-chefs#backers](https://opencollective.com/sous-chefs/backers.svg?width=600&avatarHeight=40)

### Sponsors

Support this project by becoming a sponsor. Your logo will show up here with a link to your website.

![https://opencollective.com/sous-chefs/sponsor/0/website](https://opencollective.com/sous-chefs/sponsor/0/avatar.svg?avatarHeight=100)
![https://opencollective.com/sous-chefs/sponsor/1/website](https://opencollective.com/sous-chefs/sponsor/1/avatar.svg?avatarHeight=100)
![https://opencollective.com/sous-chefs/sponsor/2/website](https://opencollective.com/sous-chefs/sponsor/2/avatar.svg?avatarHeight=100)
![https://opencollective.com/sous-chefs/sponsor/3/website](https://opencollective.com/sous-chefs/sponsor/3/avatar.svg?avatarHeight=100)
![https://opencollective.com/sous-chefs/sponsor/4/website](https://opencollective.com/sous-chefs/sponsor/4/avatar.svg?avatarHeight=100)
![https://opencollective.com/sous-chefs/sponsor/5/website](https://opencollective.com/sous-chefs/sponsor/5/avatar.svg?avatarHeight=100)
![https://opencollective.com/sous-chefs/sponsor/6/website](https://opencollective.com/sous-chefs/sponsor/6/avatar.svg?avatarHeight=100)
![https://opencollective.com/sous-chefs/sponsor/7/website](https://opencollective.com/sous-chefs/sponsor/7/avatar.svg?avatarHeight=100)
![https://opencollective.com/sous-chefs/sponsor/8/website](https://opencollective.com/sous-chefs/sponsor/8/avatar.svg?avatarHeight=100)
![https://opencollective.com/sous-chefs/sponsor/9/website](https://opencollective.com/sous-chefs/sponsor/9/avatar.svg?avatarHeight=100)
