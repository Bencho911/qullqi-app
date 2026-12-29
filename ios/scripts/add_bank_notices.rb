#!/usr/bin/env ruby
# frozen_string_literal: true

# Añade al proyecto de Xcode la lectura de los avisos del banco:
#   - la cola, el filtro, el envío y el atajo «Guardar aviso del banco», dentro
#     de Runner (los App Intents que van en otro módulo a veces no salen en Atajos),
#   - sus pruebas y sus ejemplos, en RunnerTests,
#   - con --compartir, la extensión «Compartir › Inti» y el App Group que necesita.
#
# Sin la extensión no hace falta el App Group: sirve también para instalar con un
# Apple ID gratuito. AppDelegate busca la lectura por su nombre, así que la app
# compila igual si este script no se corre.
#
# Uso:  ruby ios/scripts/add_bank_notices.rb [--compartir]

require_relative 'xcode_project'

project = XcodeProject.new
runner = project.runner
privacy = project.file('Shared/PrivacyInfo.xcprivacy')

project.compile('Shared', runner)
project.compile('Runner/BankNotices', runner)
project.link_optionally('AppIntents')
runner.add_resources([privacy])

tests = project.target('RunnerTests')
project.compile('RunnerTests', tests)
tests.add_resources([project.file('RunnerTests/avisos_ejemplos.json')])

if ARGV.include?('--compartir') && project.target('IntiShare').nil?
  project.use_app_group
  share = project.add_extension('IntiShare', '15.0')
  project.compile('Shared', share)
  share.add_resources([privacy])
end

project.save
puts 'Listo: la lectura de los avisos del banco quedó en Runner.'
