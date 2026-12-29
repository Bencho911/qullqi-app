#!/usr/bin/env ruby
# frozen_string_literal: true

# Añade al proyecto de Xcode:
#   - la extensión de widgets "IntiWidget" (SwiftUI + WidgetKit),
#   - los atajos de Siri/Atajos (IntiShortcuts.swift) dentro de Runner,
#   - el App Group `group.co.inti.app` (entitlements) en ambos.
#
# Uso:  ruby ios/scripts/add_widget_extension.rb

require_relative 'xcode_project'

project = XcodeProject.new

if project.target('IntiWidget')
  puts 'IntiWidget ya existe: no hay nada que hacer.'
  exit 0
end

project.runner.add_file_references([project.file('Runner/IntiShortcuts.swift')])
project.link_optionally('AppIntents')
project.use_app_group
project.add_extension('IntiWidget', '16.0')
project.save
puts 'Listo: widgets añadidos y atajos incluidos en Runner.'
