# Renderr export - exports each scene of the active model for Renderr v2:
#   NN-<scene>-model.png   the scene as seen in SketchUp (style of the scene)
#   NN-<scene>-id.png      flat-colour material ID map (one exact colour per material)
#   renderr-export.json    scenes + materials (name, id colour, original colour, texture)
# The model is left unchanged: material edits run inside an aborted operation and
# every rendering/shadow option touched is restored.
require 'sketchup.rb'
require 'json'

module Renderr
  module Export
    WIDTH = 1800
    BACKGROUND = [0, 0, 0].freeze          # sky / nothing
    DEFAULT_FACE = [255, 255, 255].freeze  # faces without any material
    JSON_NAME = 'renderr-export.json'.freeze

    # ------------------------------------------------------------ materials
    # Materials that are actually painted on something (faces, groups, components).
    def self.used_materials(model)
      used = {}
      seen = {}
      walk = lambda do |ents|
        ents.each do |e|
          case e
          when Sketchup::Face
            used[e.material] = true if e.material
            used[e.back_material] = true if e.back_material
          when Sketchup::Group, Sketchup::ComponentInstance
            used[e.material] = true if e.material
            d = e.definition
            next if seen[d]
            seen[d] = true
            walk.call(d.entities)
          end
        end
      end
      walk.call(model.entities)
      model.materials.select { |m| used[m] }
    end

    # Distinct, saturated colours; never black/white (reserved) and never repeated.
    def self.id_colors(n)
      out = []
      i = 0
      while out.size < n
        h = (i * 0.618033988749895) % 1.0
        s = [0.95, 0.65][(i / 7) % 2]
        v = [0.95, 0.75, 0.55][(i / 14) % 3]
        rgb = hsv(h, s, v)
        out << rgb unless out.include?(rgb) || rgb == BACKGROUND || rgb == DEFAULT_FACE
        i += 1
      end
      out
    end

    def self.hsv(h, s, v)
      k = (h * 6).floor
      f = h * 6 - k
      p = v * (1 - s); q = v * (1 - f * s); t = v * (1 - (1 - f) * s)
      r, g, b = [[v, t, p], [q, v, p], [p, v, t], [p, q, v], [t, p, v], [v, p, q]][k % 6]
      [r, g, b].map { |c| (c * 255).round }
    end

    def self.hex(rgb)
      format('#%02X%02X%02X', *rgb[0, 3])
    end

    # ------------------------------------------------------------ options
    # Overrides used only while writing the ID map. Keys missing in a SketchUp
    # version are skipped.
    RO_FLAT = {
      'RenderMode' => 2,               # shaded, no textures: face = material colour
      'Texture' => false,
      'EdgeDisplayMode' => 0,          # no edges
      'DrawSilhouettes' => false,
      'DrawDepthQue' => false,
      'DrawLineEnds' => false,
      'ExtendLines' => false,
      'DrawHidden' => false,
      'DisplayFog' => false,
      'DisplayColorByLayer' => false,
      'DisplaySectionPlanes' => false,
      'SectionCutFilled' => false,
      'SectionCutWidth' => 1,
      'DrawGround' => false,
      'DrawHorizon' => false,
      'DisplayWatermarks' => false,
      'DisplayInstanceAxes' => false,
      'HideConstructionGeometry' => true,
      'DisplaySketchAxes' => false,
      'ModelTransparency' => false,
      'MaterialTransparency' => false,
      'FaceColorMode' => 0,
      'BackgroundColor' => Sketchup::Color.new(*BACKGROUND),
      'FaceFrontColor' => Sketchup::Color.new(*DEFAULT_FACE),
      'FaceBackColor' => Sketchup::Color.new(*DEFAULT_FACE),
      'SectionDefaultCutColor' => Sketchup::Color.new(*BACKGROUND)
    }.freeze
    # Uniform light: shading follows the sun sliders; with Light 0 every face gets only
    # ambient light. Measured in SketchUp 2026: rendered = colour x (0.2 + Dark/100)
    # (Dark 100 -> x1.2, Dark 83 -> x1.03), so Dark 80 gives the exact colour.
    SI_FLAT = {
      'DisplayShadows' => false,
      'UseSunForAllShading' => true,
      'Light' => 0,
      'Dark' => 80
    }.freeze

    def self.override(store, flat)
      saved = {}
      keys = store.keys
      flat.each do |k, v|
        next unless keys.include?(k)
        saved[k] = store[k]
        begin
          store[k] = v
        rescue StandardError
          saved.delete(k)
        end
      end
      saved
    end

    def self.restore(store, saved)
      saved.each { |k, v| begin; store[k] = v; rescue StandardError; end }
    end

    # ------------------------------------------------------------ export
    def self.safe(name)
      name.to_s.gsub(/[^0-9A-Za-z_\-]+/, '_').gsub(/^_+|_+$/, '')[0, 40]
    end

    def self.write(view, path, height, antialias)
      view.write_image(filename: path, width: WIDTH, height: height,
                       antialias: antialias, transparent: false)
    end

    def self.pick_folder(model)
      base = model.path.to_s.empty? ? File.join(ENV['USERPROFILE'].to_s, 'Desktop') : File.dirname(model.path)
      default = File.join(base, 'renderr-export')
      dir = UI.select_directory(title: 'Renderr: export folder', directory: base)
      return nil if dir.nil? && !UI.messagebox("Use #{default}?", MB_YESNO).eql?(IDYES)
      dir ||= default
      Dir.mkdir(dir) unless File.directory?(dir)
      dir
    end

    def self.run(dir = nil)
      model = Sketchup.active_model
      view = model.active_view
      pages = model.pages.to_a
      if pages.empty?
        UI.messagebox('Renderr: the model has no scenes. Save the views as scenes first.')
        return
      end
      dir ||= pick_folder(model)
      return unless dir

      t0 = Time.now
      was_modified = model.modified?
      mats = used_materials(model)
      cols = id_colors(mats.size)
      mat_info = mats.each_with_index.map do |m, i|
        { 'name' => m.display_name, 'idColor' => hex(cols[i]),
          'originalColor' => hex(m.color.to_a), 'alpha' => m.alpha.round(3),
          'texture' => (m.texture ? File.basename(m.texture.filename.to_s) : nil) }
      end

      page_opts = model.options['PageOptions']
      transition = page_opts['ShowTransition']
      page_opts['ShowTransition'] = false
      original_page = model.pages.selected_page
      scenes = []
      height = nil

      begin
        pages.each_with_index do |page, idx|
          model.pages.selected_page = page
          view.refresh
          vw = view.vpwidth.to_f
          vh = view.vpheight.to_f
          height = (WIDTH * vh / vw).round
          stem = format('%02d-%s', idx + 1, safe(page.name))
          model_png = "#{stem}-model.png"
          id_png = "#{stem}-id.png"

          # 1) model view, exactly as the scene's style shows it
          write(view, File.join(dir, model_png), height, true)

          # 2) ID map: recolour materials inside an operation that is aborted afterwards
          ro_saved = override(model.rendering_options, RO_FLAT)
          si_saved = override(model.shadow_info, SI_FLAT)
          model.start_operation('Renderr ID map', true)
          begin
            mats.each_with_index do |m, i|
              m.color = Sketchup::Color.new(*cols[i])
              m.alpha = 1.0
            end
            view.refresh
            write(view, File.join(dir, id_png), height, false)
          ensure
            model.abort_operation
            restore(model.shadow_info, si_saved)
            restore(model.rendering_options, ro_saved)
          end

          cam = view.camera
          scenes << {
            'index' => idx + 1, 'name' => page.name,
            'modelImage' => model_png, 'idImage' => id_png,
            'camera' => {
              'eye' => cam.eye.to_a.map { |c| c.to_f.round(2) },
              'target' => cam.target.to_a.map { |c| c.to_f.round(2) },
              'up' => cam.up.to_a.map { |c| c.to_f.round(4) },
              'fov' => cam.perspective? ? cam.fov.round(2) : nil,
              'perspective' => cam.perspective?
            }
          }
        end
      ensure
        model.pages.selected_page = original_page if original_page
        page_opts['ShowTransition'] = transition
        view.refresh
      end

      data = {
        'version' => 1,
        'generator' => 'Renderr Export 0.1.0 (SketchUp)',
        'model' => model.path.to_s.empty? ? model.title : File.basename(model.path, '.skp'),
        'exportedAt' => Time.now.strftime('%Y-%m-%dT%H:%M:%S'),
        'imageSize' => [WIDTH, height],
        'background' => hex(BACKGROUND),
        'defaultFace' => hex(DEFAULT_FACE),
        'scenes' => scenes,
        'materials' => mat_info
      }
      File.write(File.join(dir, JSON_NAME), JSON.pretty_generate(data), mode: 'w:UTF-8')
      secs = (Time.now - t0).round(1)
      msg = "Renderr: #{scenes.size} scenes, #{mats.size} materials -> #{dir} (#{secs}s)" \
            "#{model.modified? && !was_modified ? '  WARNING: model marked modified' : ''}"
      puts msg
      Sketchup.status_text = msg
      msg
    end

    unless file_loaded?(__FILE__)
      menu = UI.menu('Extensions').add_submenu('Renderr')
      menu.add_item('Export scenes for Renderr') { run }
      file_loaded(__FILE__)
    end
  end
end
