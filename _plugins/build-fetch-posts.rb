# frozen_string_literal: true

require "cgi"
require "json"
require "net/http"
require "time"
require "uri"

require "nokogiri"

module ZbpPosts
  module BuildFetcher
    API_URL = "http://192.168.1.58:6609/zb_system/api.php"
    PER_PAGE = 50
    TIMEOUT = 15

    module_function

    def slugify(value, fallback)
      slug = value.to_s.unicode_normalize(:nfkd)
                  .encode("ASCII", invalid: :replace, undef: :replace, replace: "")
                  .downcase
                  .gsub(/[^a-z0-9]+/, "-")
                  .gsub(/\A-+|-+\z/, "")
      slug.empty? ? fallback.to_s : slug
    end

    class Client
      def initialize(api_url:, per_page:, timeout:)
        @api_uri = URI(api_url)
        @per_page = per_page
        @timeout = timeout
      end

      def fetch
        posts = fetch_paginated("post")
        categories = fetch_paginated("category").each_with_object({}) do |item, hash|
          hash[item["ID"].to_s] = item
        end
        tags = fetch_tags(posts)

        { posts: posts, categories: categories, tags: tags }
      ensure
        @http&.finish if @http&.started?
      end

      private

      def fetch_paginated(mod)
        page = 1
        items = []

        loop do
          data = request("mod" => mod, "act" => "list", "page" => page, "perpage" => @per_page)["data"] || {}
          list = Array(data["list"])
          items.concat(list)

          pagebar = data["pagebar"] || {}
          page += 1
          break if list.empty? || page > pagebar["PageAll"].to_i
        end

        items
      end

      def fetch_tags(posts)
        tag_ids = posts.flat_map do |post|
          post["Tag"].to_s.scan(/\{(\d+)\}/).flatten.map(&:to_i)
        end.uniq

        tag_ids.each_with_object({}) do |id, hash|
          payload = request("mod" => "tag", "act" => "get", "id" => id)
          tag = payload.dig("data", "tag")
          hash[id.to_s] = tag if tag
        rescue StandardError => e
          Jekyll.logger.warn "Z-Blog:", "failed to load tag #{id}: #{e.message}"
        end
      end

      def request(params)
        last_error = nil
        2.times do |attempt|
          begin
            payload = parse_response(perform_request(params))
            code = payload["code"].to_i
            return payload if code.zero? || code == 200

            raise "Z-Blog API error (code=#{payload["code"]}): #{payload["message"]}"
          rescue StandardError => e
            last_error = e
            @http&.finish if @http&.started?
            @http = nil
            retry if attempt.zero?
          end
        end

        raise "Z-Blog API request failed: #{last_error.message}"
      end

      def perform_request(params)
        uri = @api_uri.dup
        query = URI.encode_www_form(params)
        uri.query = [uri.query, query].compact.reject(&:empty?).join("&")

        http = connection
        request = Net::HTTP::Get.new(uri.request_uri)
        request["Accept"] = "application/json"
        request["User-Agent"] = "exyone-jekyll-build-fetcher/1.0"
        http.request(request)
      end

      def connection
        @http ||= Net::HTTP.new(@api_uri.host, @api_uri.port).tap do |http|
          http.use_ssl = @api_uri.scheme == "https"
          http.open_timeout = @timeout
          http.read_timeout = @timeout
          http.write_timeout = @timeout if http.respond_to?(:write_timeout=)
          http.start
        end
      end

      def parse_response(response)
        unless response.is_a?(Net::HTTPSuccess)
          raise "HTTP #{response.code} #{response.message}"
        end

        JSON.parse(response.body.to_s)
      rescue JSON::ParserError => e
        raise "invalid JSON response: #{e.message}"
      end
    end

    class HtmlToMarkdown
      def convert(html)
        source = CGI.unescapeHTML(html.to_s)
        fragment = Nokogiri::HTML::DocumentFragment.parse(source)
        output = fragment.children.map { |node| render_block(node) }.join
        cleanup(output)
      end

      private

      def render_block(node)
        if node.text?
          return node.text.strip.empty? ? "" : escape_text(node.text)
        end
        return "" unless node.element?

        name = node.name.downcase
        case name
        when "p"
          render_paragraph(node)
        when "h1", "h2", "h3", "h4", "h5", "h6"
          render_heading(node)
        when "ul", "ol"
          "\n\n#{render_list(node)}\n\n"
        when "blockquote"
          render_blockquote(node)
        when "pre"
          "\n\n#{render_code_block(node)}\n\n"
        when "div"
          render_div(node)
        when "table"
          render_table_block(node)
        when "hr"
          "\n\n---\n\n"
        when "br"
          "  \n"
        when "img"
          render_image(node)
        when "head", "script", "style", "noscript", "template"
          ""
        when "body", "html"
          render_children_block(node)
        else
          render_children_block(node)
        end
      end

      def render_inline(node)
        if node.text?
          return escape_text(node.text)
        end
        return "" unless node.element?

        name = node.name.downcase
        case name
        when "br"
          "  \n"
        when "img"
          render_image(node)
        when "a"
          render_link(node)
        when "strong", "b"
          emphasis(node, "**")
        when "em", "i"
          emphasis(node, "*")
        when "del", "s", "strike"
          emphasis(node, "~~")
        when "code"
          render_inline_code(node)
        when "span"
          if node["class"].to_s.split.include?("editormd-tex")
            "$#{node.text.strip}$"
          else
            render_children_inline(node)
          end
        when "p"
          render_paragraph(node)
        when "div"
          render_div(node)
        when "ul", "ol"
          "\n\n#{render_list(node)}\n\n"
        when "blockquote"
          render_blockquote(node)
        when "pre"
          "\n\n#{render_code_block(node)}\n\n"
        when "table"
          render_table_block(node)
        when "hr"
          "\n\n---\n\n"
        when "head", "script", "style", "noscript", "template"
          ""
        else
          render_children_inline(node)
        end
      end

      def render_children_block(node)
        node.children.map { |child| render_block(child) }.join
      end

      def render_children_inline(node)
        node.children.map { |child| render_inline(child) }.join
      end

      def escape_text(text)
        text.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
      end

      def emphasis(node, marker)
        inner = render_children_inline(node)
        match = inner.match(/\A(\s*)(.*?)(\s*)\z/m)
        return inner unless match

        "#{match[1]}#{marker}#{match[2]}#{marker}#{match[3]}"
      end

      def render_paragraph(node)
        if node["class"].to_s.split.include?("editormd-tex")
          tex = node.text.strip
          return "\n\n$$\n#{tex}\n$$\n\n" unless tex.empty?
        end

        inner = render_children_inline(node).strip
        inner.empty? ? "" : "\n\n#{inner}\n\n"
      end

      def render_heading(node)
        level = node.name[1].to_i
        inner = render_children_inline(node).strip
        inner.empty? ? "" : "\n\n#{'#' * level} #{inner}\n\n"
      end

      def render_link(node)
        classes = node["class"].to_s.split
        inner = render_children_inline(node)

        if inner.strip.empty? && (classes.include?("header-link") || classes.include?("reference-link"))
          return ""
        end

        href = node["href"].to_s
        return inner if href.empty?

        title = node["title"].to_s
        title_part = title.empty? ? "" : %( "#{title.gsub('"', '\\"')}")
        "[#{inner}](#{format_destination(href)}#{title_part})"
      end

      def render_image(node)
        src = node["src"].to_s
        return "" if src.empty?

        extra_attributes = node.attribute_nodes.map(&:name) - %w[src alt title]
        return node.to_html if extra_attributes.any?

        alt = node["alt"].to_s.gsub("]", "\\]")
        title = node["title"].to_s
        title_part = title.empty? ? "" : %( "#{title.gsub('"', '\\"')}")
        "![#{alt}](#{format_destination(src)}#{title_part})"
      end

      def format_destination(url)
        return url unless url.match?(/[\s()]/)

        encoded = url.gsub("<", "%3C").gsub(">", "%3E")
        "<#{encoded}>"
      end

      def render_inline_code(node)
        text = node.text.gsub(/\r\n?/, "\n")
        text = text.tr("\n", " ")
        delimiter = "`"
        delimiter += "`" while text.include?(delimiter)
        padding = text.start_with?("`") || text.end_with?("`") ? " " : ""
        "#{delimiter}#{padding}#{text}#{padding}#{delimiter}"
      end

      def render_div(node)
        if code_block_container?(node)
          "\n\n#{render_code_block(node)}\n\n"
        else
          inner = render_children_block(node)
          inner.strip.empty? ? "" : "\n\n#{inner}\n\n"
        end
      end

      def code_block_container?(node)
        classes = node["class"].to_s.split
        classes.any? do |klass|
          klass == "highlight" || klass == "highlighter-rouge" || klass.start_with?("language-")
        end
      end

      def render_code_block(node)
        code = node.at_css("code")
        text = code ? code.text : (node.name.downcase == "pre" ? node.text : node.at_css("pre")&.text || node.text)
        language = detect_language(node, code)
        fenced_code(text, language)
      end

      def detect_language(*nodes)
        nodes.compact.each do |node|
          classes = node["class"].to_s.split
          language_class = classes.find { |klass| klass.start_with?("language-") }
          return language_class.sub(/\Alanguage-/, "") if language_class
        end
        nil
      end

      def fenced_code(text, language)
        text = text.to_s.gsub(/\r\n?/, "\n").chomp("\n")
        longest_run = text.scan(/`+/).map(&:length).max.to_i
        fence = "`" * [3, longest_run + 1].max
        language = language.to_s.strip.downcase
        "#{fence}#{language}\n#{text}\n#{fence}"
      end

      def render_blockquote(node)
        inner = cleanup(node.children.map { |child| render_block(child) }.join).sub(/\n+\z/, "")
        return "" if inner.empty?

        quoted = inner.split("\n", -1).map { |line| line.empty? ? ">" : "> #{line}" }.join("\n")
        classes = node["class"].to_s.split
        prompt = classes.find { |klass| klass.start_with?("prompt-") }
        suffix = prompt ? "\n{: .#{prompt} }" : ""
        "\n\n#{quoted}#{suffix}\n\n"
      end

      def render_list(node)
        ordered = node.name.downcase == "ol"
        items = node.element_children.select { |child| child.name.downcase == "li" }

        items.each_with_index.map do |item, index|
          marker = ordered ? "#{index + 1}. " : "- "
          content = render_list_item(item)
          lines = content.split("\n", -1)
          first = "#{marker}#{lines.shift.to_s}"
          rest = lines.map { |line| line.empty? ? "" : "    #{line}" }
          ([first] + rest).join("\n")
        end.join("\n")
      end

      def render_list_item(item)
        parts = []
        inline_buffer = +""

        item.children.each do |child|
          if child.element? && %w[ul ol].include?(child.name.downcase)
            flush_inline(parts, inline_buffer)
            inline_buffer = +""
            parts << render_list(child)
          elsif child.element? && %w[p div blockquote pre table].include?(child.name.downcase)
            flush_inline(parts, inline_buffer)
            inline_buffer = +""
            block = render_block(child).strip
            parts << block unless block.empty?
          else
            inline_buffer << render_inline(child)
          end
        end

        flush_inline(parts, inline_buffer)
        parts.join("\n")
      end

      def flush_inline(parts, buffer)
        text = buffer.strip
        parts << text unless text.empty?
      end

      def render_table_block(node)
        if layout_table?(node)
          "\n\n#{node.to_html.strip}\n\n"
        else
          table = render_table(node)
          table.empty? ? "" : "\n\n#{table}\n\n"
        end
      end

      def layout_table?(node)
        return true unless node["style"].to_s.strip.empty?

        node.css("td, th").any? do |cell|
          cell["style"].to_s.match?(/width|vertical-align|padding/i)
        end
      end

      def render_table(node)
        rows = node.css("tr").map do |row|
          row.xpath("./th|./td").map { |cell| render_table_cell(cell) }
        end
        rows.reject!(&:empty?)
        return "" if rows.empty?

        header = rows.shift
        width = ([header.length] + rows.map(&:length)).max
        output = []
        output << table_row(header, width)
        output << "| #{Array.new(width, "---").join(" | ")} |"
        rows.each { |row| output << table_row(row, width) }
        output.join("\n")
      end

      def table_row(cells, width)
        padded = cells + Array.new(width - cells.length, "")
        "| #{padded.join(' | ')} |"
      end

      def render_table_cell(cell)
        text = cell.children.map { |child| render_inline(child) }.join
        text = text.gsub(/[ \t]*\n+[ \t]*/, "<br>").strip
        text.gsub("|", "\\|")
      end

      def cleanup(text)
        lines = text.gsub(/\r\n?/, "\n").split("\n", -1)
        output = []
        fence = nil
        blank_seen = false

        lines.each do |line|
          if fence
            output << line
            if line.strip.match?(/\A#{Regexp.escape(fence[:char])}{#{fence[:length]},}\z/)
              fence = nil
            end
          elsif (match = line.match(/\A\s*(`{3,}|~{3,})/))
            marker = match[1]
            fence = { char: marker[0], length: marker.length }
            output << line
            blank_seen = false
          elsif line.strip.empty?
            unless blank_seen || output.empty?
              output << ""
              blank_seen = true
            end
          else
            output << line
            blank_seen = false
          end
        end

        output.pop while output.last && output.last.empty?
        output.shift while output.first && output.first.empty?
        return "" if output.empty?

        "#{output.join("\n")}\n"
      end
    end

    class Generator < Jekyll::Generator
      safe true
      priority :highest

      def generate(site)
        Jekyll.logger.info "Posts:", "fetching remote posts from #{API_URL}"
        client = Client.new(api_url: API_URL, per_page: PER_PAGE, timeout: TIMEOUT)
        remote = client.fetch

        categories = remote[:categories]
        tags = remote[:tags]
        converter = HtmlToMarkdown.new
        used_slugs = {}
        documents = []

        remote[:posts].each do |post|
          documents << build_document(site, post, categories, tags, converter, used_slugs)
        end

        # The Z-Blog site is the single source of truth: ignore any local _posts.
        site.posts.docs.replace(documents)
        site.posts.docs.sort!
        Jekyll.logger.info "Posts:", "loaded #{documents.length} remote posts"
      end

      private

      def build_document(site, post, categories, tags, converter, used_slugs)
        id = post["ID"].to_s
        title = CGI.unescapeHTML(post["Title"].to_s)
        slug = unique_slug(BuildFetcher.slugify(post["Alias"], "post-#{id}"), id, used_slugs)

        category_id = post["CateID"].to_s
        category = categories[category_id]
        category_slug = if category
                          BuildFetcher.slugify(category["Alias"], "category-#{category_id}")
                        else
                          "uncategorized"
                        end

        tag_slugs = post["Tag"].to_s.scan(/\{(\d+)\}/).flatten.map do |tag_id|
          tag = tags[tag_id]
          BuildFetcher.slugify(tag && tag["Alias"], "tag-#{tag_id}")
        end.uniq

        timestamp = post["PostTime"].to_i
        timestamp = post["CreateTime"].to_i if timestamp <= 0
        timestamp = site.time.to_i if timestamp <= 0
        date = Time.at(timestamp).utc

        body = converter.convert(post["Content"])
        body = protect_liquid(body)

        data = {
          "title" => title,
          "date" => date.iso8601,
          "categories" => [category_slug],
          "tags" => tag_slugs,
          "slug" => slug
        }
        data["math"] = true if body.include?("$$")
        data["pin"] = true if post["IsTop"].to_i == 1
        update_time = post["UpdateTime"].to_i
        if update_time > timestamp
          data["last_modified_at"] = Time.at(update_time).utc.iso8601
        end

        path = site.in_source_dir("_posts", "#{date.strftime('%Y-%m-%d')}-#{slug}.md")
        document = Jekyll::Document.new(path, site: site, collection: site.posts)
        document.send(:merge_defaults)
        document.merge_data!(data)
        document.content = body
        document.send(:populate_title)
        document.send(:populate_categories)
        document.send(:populate_tags)
        document.send(:generate_excerpt)
        document
      end

      def protect_liquid(markdown)
        # Render literal {{ / {% from post content through Liquid instead of
        # executing them as template code.
        markdown.gsub("{{", '{{ "{{" }}').gsub("{%", '{{ "{%" }}')
      end

      def unique_slug(slug, id, used_slugs)
        if used_slugs.key?(slug)
          candidate = "#{slug}-#{id}"
          candidate = "#{slug}-#{id}-#{used_slugs.length + 1}" if used_slugs.key?(candidate)
          used_slugs[candidate] = true
          candidate
        else
          used_slugs[slug] = true
          slug
        end
      end
    end
  end
end
