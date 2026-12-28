# Run once from client/ios with the xcodeproj gem installed.
require 'xcodeproj'
project = Xcodeproj::Project.open('Runner.xcodeproj')
exit if project.targets.any? { |t| t.name == 'PacketTunnel' }
runner = project.targets.find { |t| t.name == 'Runner' }
ext = project.new_target(:app_extension, 'PacketTunnel', :ios, '15.0')
runner.add_dependency(ext)
group = project.main_group['Runner']
vault = group.new_file('Vault.swift')
runner.add_file_references([vault, group.new_file('Bridge.swift')])
ext.add_file_references([vault, project.main_group.new_group('PacketTunnel', 'PacketTunnel').new_file('PacketTunnelProvider.swift')])
embed = runner.new_copy_files_build_phase('Embed Packet Tunnel')
embed.dst_subfolder_spec = '13'
embed.add_file_reference(ext.product_reference).settings = {'ATTRIBUTES'=>['RemoveHeadersOnCopy']}
runner.build_phases.move(embed, 0)
runner.build_configurations.each { |cfg| cfg.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Bridge.entitlements' }
ext.build_configurations.each do |cfg|
  cfg.build_settings.merge!({
    'SWIFT_VERSION'=>'5.0', 'CODE_SIGN_ENTITLEMENTS'=>'Bridge.entitlements',
    'PRODUCT_BUNDLE_IDENTIFIER'=>'net.homenetbridge.homenetBridge.PacketTunnel',
    'SKIP_INSTALL'=>'YES', 'APPLICATION_EXTENSION_API_ONLY'=>'YES',
    'ENABLE_USER_SCRIPT_SANDBOXING'=>'NO', 'INFOPLIST_FILE'=>'PacketTunnel/Info.plist',
    'LIBRARY_SEARCH_PATHS'=>['$(inherited)', '$(CONFIGURATION_BUILD_DIR)']
  })
end
pkg = project.new(Xcodeproj::Project::Object::XCRemoteSwiftPackageReference)
pkg.repositoryURL = 'https://github.com/WireGuard/wireguard-apple.git'
pkg.requirement = {'kind'=>'revision','revision'=>'2fec12a6e1f6e3460b6ee483aa00ad29cddadab1'}
project.root_object.package_references << pkg
dep = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
dep.package = pkg
dep.product_name = 'WireGuardKit'
ext.package_product_dependencies << dep
link = project.new(Xcodeproj::Project::Object::PBXBuildFile)
link.product_ref = dep
ext.frameworks_build_phase.files << link
phase = ext.new_shell_script_build_phase('Build WireGuard Go')
phase.shell_script = <<~'SH'
  set -eu
  export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
  src="${BUILD_DIR%Build/*}SourcePackages/checkouts/wireguard-apple/Sources/WireGuardKitGo"
  /usr/bin/make -C "$src"
SH
ext.build_phases.move(phase, 0)
project.save
