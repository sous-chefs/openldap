control 'tls-enabled' do
  describe file '/var/lib/ldap/accesslog/data.mdb' do
    it { should exist }
  end

  describe port '636' do
    it { should be_listening }
  end
end
