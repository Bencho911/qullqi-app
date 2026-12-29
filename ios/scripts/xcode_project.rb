# frozen_string_literal: true

# Lo que comparten los scripts que le agregan piezas a Runner.xcodeproj.
# Codemagic los corre en un Mac antes de compilar (ver codemagic.yaml).
# Repetirlos no agrega nada dos veces.
#
# Requiere la gema `xcodeproj` (viene con CocoaPods).

require 'xcodeproj'

class XcodeProject
  ROOT = File.expand_path('..', __dir__) # carpeta ios/
  APP_BUNDLE_ID = 'co.inti.app'
  EMBED = 'Embed Foundation Extensions'

  attr_reader :runner

  def initialize
    @project = Xcodeproj::Project.open(File.join(ROOT, 'Runner.xcodeproj'))
    @runner = target('Runner')
    abort 'No encontré el target Runner' if @runner.nil?
  end

  def target(name)
    @project.targets.find { |t| t.name == name }
  end

  def save
    order = runner.build_phases.map { |p| p.respond_to?(:name) && p.name ? p.name : p.isa }
    puts "Fases de Runner: #{order.join(' > ')}"
    @project.save
  end

  # La referencia a un archivo de ios/ («Runner/Info.plist»). Crea los grupos
  # que falten, uno por carpeta.
  def file(path)
    *folders, name = path.split('/')
    group = folders.reduce(@project.main_group) do |parent, folder|
      parent.find_subpath(folder, false) || parent.new_group(folder, folder)
    end
    group.files.find { |f| f.path == name } || group.new_file(name)
  end

  # Compila en esos targets todos los .swift de una carpeta de ios/.
  def compile(folder, *targets)
    names = Dir.children(File.join(ROOT, folder)).select { |f| f.end_with?('.swift') }.sort
    abort "No hay archivos .swift en ios/#{folder}" if names.empty?
    refs = names.map { |name| file("#{folder}/#{name}") }
    targets.each { |target| target.add_file_references(refs) }
  end

  # La app abre desde iOS 15 y App Intents existe desde iOS 16: si no queda como
  # opcional, en iOS 15 la app no abriría.
  def link_optionally(framework)
    runner.build_configurations.each do |config|
      flags = Array(config.build_settings['OTHER_LDFLAGS'] || '$(inherited)')
      next if flags.include?(framework)

      config.build_settings['OTHER_LDFLAGS'] = flags + ['-weak_framework', framework]
    end
  end

  # El App Group: lo que ven a la vez la app y sus extensiones.
  def use_app_group
    file('Runner/Runner.entitlements')
    runner.build_configurations.each do |config|
      config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
    end
  end

  # Crea la extensión de ios/<name>/, con sus .swift, su Info.plist y su
  # <name>.entitlements, y la incrusta en la app. Devuelve su target.
  def add_extension(name, deployment)
    ext = @project.new_target(:app_extension, name, :ios, deployment)
    compile(name, ext)
    file("#{name}/Info.plist")
    file("#{name}/#{name}.entitlements")

    runner_configs = runner.build_configurations.to_h { |c| [c.name, c] }
    ext.build_configurations.each do |config|
      settings = config.build_settings
      # Hereda el xcconfig de Flutter para tener FLUTTER_BUILD_NAME/NUMBER.
      runner_config = runner_configs[config.name]
      config.base_configuration_reference = runner_config.base_configuration_reference if runner_config

      settings['PRODUCT_BUNDLE_IDENTIFIER'] = "#{APP_BUNDLE_ID}.#{name}"
      settings['PRODUCT_NAME'] = '$(TARGET_NAME)'
      settings['INFOPLIST_FILE'] = "#{name}/Info.plist"
      settings['CODE_SIGN_ENTITLEMENTS'] = "#{name}/#{name}.entitlements"
      settings['CODE_SIGN_STYLE'] = 'Automatic'
      settings['SWIFT_VERSION'] = '5.0'
      settings['IPHONEOS_DEPLOYMENT_TARGET'] = deployment
      settings['TARGETED_DEVICE_FAMILY'] = '1,2'
      settings['SKIP_INSTALL'] = 'YES'
      settings['MARKETING_VERSION'] = '$(FLUTTER_BUILD_NAME)'
      settings['CURRENT_PROJECT_VERSION'] = '$(FLUTTER_BUILD_NUMBER)'
      settings['LD_RUNPATH_SEARCH_PATHS'] = [
        '$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks'
      ]
      settings['GENERATE_INFOPLIST_FILE'] = 'NO'
      settings['ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS'] = 'NO'
    end

    runner.add_dependency(ext)
    embed(ext)
    ext
  end

  private

  def embed(ext)
    phase = runner.copy_files_build_phases.find { |p| p.name == EMBED }
    if phase.nil?
      phase = runner.new_copy_files_build_phase(EMBED)
      phase.dst_subfolder_spec = '13' # PlugIns
    end
    build_file = phase.add_file_reference(ext.product_reference, true)
    build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

    # Debe ir ANTES de "Thin Binary": si va después, Xcode detecta un ciclo de
    # dependencias entre las fases.
    phases = runner.build_phases
    thin = phases.index { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
    phases.move(phase, thin) if thin && phases.index(phase) > thin
  end
end
