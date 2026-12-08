require "cgi"
require "erb"
require "fileutils"
require "open3"
require "tmpdir"

module Livestream
  # Renders the stream's graphics and the YouTube thumbnails from HTML
  # templates, with a headless Chromium.
  class Graphics
    TEMPLATES = File.join(ROOT, "templates")
    ASSETS = File.join(ROOT, "assets")

    def initialize(meetup, dir)
      @meetup = meetup
      @dir = dir
    end

    # Every file, by name: [template, width, height, locals].
    def plan
      talks = @meetup.talks
      files = {
        "starting.png" => ["starting", 1920, 1080, {}],
        "ending.png" => ["ending", 1920, 1080, {}],
        "background.png" => ["background", 1920, 1080, { slides: OBS::SLIDES_BOX, camera: OBS::CAMERA_BOX }],
        "thumbnail-stream.png" => ["stream", 1280, 720, { stream_time: stream_time }]
      }
      [nil, *talks].each_with_index do |talk, index|
        files["strip-#{index}.png"] = ["strip", 1920, 1080, { talk: }]
        files["lower-third-#{index}.png"] = ["lower_third", 1920, 1080, { talk: }]
        files["break-#{index}.png"] = ["break", 1920, 1080, { next_talk: talks[index] }]
        files["thumbnail-#{index}-#{talk.slug}.png"] = ["thumbnail", 1280, 720, { talk: }] if talk
      end
      files
    end

    def render(only: nil)
      FileUtils.mkdir_p(@dir)
      browser = self.class.browser or abort "Install Chromium (or Google Chrome) to render the graphics."
      html_dir = File.join(@dir, "html")
      FileUtils.mkdir_p(html_dir)
      plan.filter_map do |file, (template, width, height, locals)|
        next if only && !file.match?(only)

        html = File.join(html_dir, file.sub(/\.png\z/, ".html"))
        File.write(html, page(template, width, height, locals))
        screenshot(browser, html, File.join(@dir, file), width, height)
        file
      end
    end

    def page(template, width, height, locals)
      body = erb(template, meetup: @meetup, **locals)
      erb("layout", css: File.join(TEMPLATES, "style.css"), width:, height:, body:)
    end

    def self.browser
      %w[chromium google-chrome-stable google-chrome chrome].find { system("command -v #{_1} >/dev/null 2>&1") }
    end

    private

    def stream_time
      start = @meetup.starts_at.to_s[/\A(\d+):(\d+)/] ? Time.new(2000, 1, 1, $1.to_i, $2.to_i) + 30 * 60 : nil
      start ? start.strftime("%H:%M") : "evening"
    end

    def erb(name, **locals)
      context = Context.new(locals)
      ERB.new(File.read(File.join(TEMPLATES, "#{name}.html.erb")), trim_mode: "-").result(context.binding_for)
    end

    def screenshot(browser, html, png, width, height)
      Dir.mktmpdir("graphics") do |profile|
        args = [browser, "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
                "--force-device-scale-factor=1", "--user-data-dir=#{profile}", "--allow-file-access-from-files",
                "--default-background-color=00000000", "--virtual-time-budget=2000",
                "--window-size=#{width},#{height}", "--screenshot=#{png}", "file://#{html}"]
        out, status = Open3.capture2e(*args)
        raise "Chromium could not render #{html}:\n#{out}" unless status.success? && File.exist?(png)
      end
    end

    # What a template sees: its locals, h() to escape and asset() for files.
    class Context
      def initialize(locals)
        locals.each { |key, value| define_singleton_method(key) { value } }
      end

      def h(text) = CGI.escapeHTML(text.to_s)

      def asset(name) = "file://#{File.join(ASSETS, name)}"

      def binding_for = binding
    end
  end
end
