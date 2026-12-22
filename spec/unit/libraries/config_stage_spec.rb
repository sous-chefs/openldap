# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../libraries/config_stage'

describe Openldap::Cookbook::ConfigStage do
  around do |example|
    Dir.mktmpdir do |directory|
      @root = directory
      example.run
    end
  end

  let(:directory) { File.join(@root, 'slapd.d') }
  let(:config) { File.join(@root, 'slapd.conf') }
  let(:candidate) { File.join(@root, 'candidate') }
  let(:stage) { described_class.new(directory, Process.uid, Process.gid) }
  let(:command) { instance_double(Mixlib::ShellOut, run_command: nil, exitstatus: 0) }

  before do
    File.write(config, 'previous')
    File.write(candidate, 'proposed')
    allow(Mixlib::ShellOut).to receive(:new).and_return(command)
  end

  after do
    stage.cleanup
    expect(Dir.glob(File.join(@root, '.slapd-*'))).to be_empty
  end

  it 'checks a static configuration without creating a configuration database' do
    expect(Mixlib::ShellOut).to receive(:new).with('slaptest', '-u', '-f', anything, user: Process.uid, group: Process.gid)
    expect(stage.verify(candidate)).to be true
    stage.activate
    expect(File.exist?(directory)).to be false
  end

  it 'preserves a symlink and its target' do
    target = File.join(@root, 'external')
    Dir.mkdir(target)
    File.write(File.join(target, 'cn=config.ldif'), 'previous')
    File.symlink(target, directory)
    expect { stage.verify(candidate) }.to raise_error(Chef::Exceptions::ValidationFailed, /symbolic link/)
    expect(File.readlink(directory)).to eq target
    expect(File.read(File.join(target, 'cn=config.ldif'))).to eq 'previous'
  end

  context 'with a configuration database' do
    before do
      Dir.mkdir(directory)
      File.write(File.join(directory, 'cn=config.ldif'), 'previous')
    end

    it 'converts outside the live directory and activates only after successful verification' do
      expect(Mixlib::ShellOut).to receive(:new).with('slaptest', '-n', '0', '-f', anything, '-F', anything, anything) do |*args|
        File.write(File.join(args[6], 'cn=config.ldif'), 'proposed')
        command
      end
      stage.verify(candidate)
      expect(File.read(File.join(directory, 'cn=config.ldif'))).to eq 'previous'
      stage.activate
      expect(File.read(File.join(directory, 'cn=config.ldif'))).to eq 'proposed'
    end

    it 'leaves both live paths alone when conversion fails' do
      allow(command).to receive(:exitstatus).and_return(1)
      expect { stage.verify(candidate) }.to raise_error(Chef::Exceptions::ValidationFailed)
      expect(File.read(config)).to eq 'previous'
      expect(File.read(File.join(directory, 'cn=config.ldif'))).to eq 'previous'
    end

    it 'rejects an incomplete conversion even with a successful exit status' do
      expect { stage.verify(candidate) }.to raise_error(Chef::Exceptions::ValidationFailed, /did not generate/)
      expect(File.read(File.join(directory, 'cn=config.ldif'))).to eq 'previous'
    end

    it 'rolls back both paths if the converted directory cannot be installed' do
      allow(Mixlib::ShellOut).to receive(:new) do |*args|
        File.write(File.join(args[6], 'cn=config.ldif'), 'proposed')
        command
      end
      stage.verify(candidate)
      File.write(config, 'proposed')
      allow(File).to receive(:rename).and_call_original
      allow(File).to receive(:rename).with(%r{/slapd\.d$}, directory).and_raise(Errno::EACCES)
      expect { stage.activate }.to raise_error(Errno::EACCES)
      expect(File.read(config)).to eq 'previous'
      expect(File.read(File.join(directory, 'cn=config.ldif'))).to eq 'previous'
    end
  end
end
