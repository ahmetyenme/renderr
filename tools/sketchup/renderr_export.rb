# Renderr export - SketchUp extension loader.
# Install: copy this file and the renderr_export/ folder into
#   %APPDATA%\SketchUp\SketchUp 2026\SketchUp\Plugins
# or, for a quick try, in Ruby Console:
#   load '<path-to-renderr>/tools/sketchup/renderr_export.rb'
require 'sketchup.rb'
require 'extensions.rb'

module Renderr
  module Export
    PATH = File.join(File.dirname(__FILE__), 'renderr_export')
    unless file_loaded?(__FILE__)
      ext = SketchupExtension.new('Renderr Export', File.join(PATH, 'main'))
      ext.description = 'Exports every scene as a model view PNG, a flat-colour material ID map PNG and renderr-export.json for Renderr.'
      ext.version = '0.1.0'
      ext.creator = 'Ahmet Yenme'
      Sketchup.register_extension(ext, true)
      file_loaded(__FILE__)
    end
  end
end
