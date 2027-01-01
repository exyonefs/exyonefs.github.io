# frozen_string_literal: true

require "cgi"
require "json"
require "net/http"
require "time"
require "uri"

require "nokogiri"

module ZbpPosts
  module BuildFetcher
    API_URL = "http://127.0.0.1:6609/zb_system/api.php"
    PER_PAGE = 50
    TIMEOUT = 15
    MAX_REQUEST_ATTEMPTS = 2
    MAX_PAGES = 10_000
    TAG_FETCH_CONCURRENCY = 8

    module_function

    def slugify(value, fallback)
      source = value.to_s
                    .encode("UTF-8", invalid: :replace, undef: :replace, replace: "")
                    .scrub
      slug = source.unicode_normalize(:nfkd)
                   .encode("ASCII", invalid: :replace, undef: :replace, replace: "")
                   .downcase
                   .gsub(/[^a-z0-9]+/, "-")
                   .gsub(/\A-+|-+\z/, "")
      slug.empty? ? fallback.to_s : slug
    end

    def extract_tag_ids(tag_field)
      tag_field.to_s.scan(/\{(\d+)\}/).flatten
    end

    class ApiError < StandardError; end

    class ApiClient
      def initialize(api_url:, per_page:, timeout:)
        @api_uri = URI(api_url)
        @per_page = per_page
        @timeout = timeout
        @http = nil
      end

      def fetch_posts
        fetch_paginated("post")
      end

      def fetch_categories
        fetch_indexed("category")
      end

      def fetch_tag(id)
        payload = request("mod" => "tag", "act" => "get", "id" => id)
        tag = hash_or_empty(payload["data"])["tag"]
        tag.is_a?(Hash) ? tag : nil
      end

      def close
        @http.finish if @http&.started?
      rescue StandardError
        nil
      ensure
        @http = nil
      end

      private

      def fetch_indexed(mod)
        fetch_paginated(mod).each_with_object({}) do |item, index|
          id = item["ID"].to_s
          next if id.empty?

          index[id] = item
        end
      end

      def fetch_paginated(mod)
        page = 1
        items = []

        loop do
          payload = request("mod" => mod, "act" => "list", "page" => page, "perpage" => @per_page)
          data = hash_or_empty(payload["data"])
          list = data["list"].is_a?(Array) ? data["list"] : []
          items.concat(list.select { |item| item.is_a?(Hash) })

          total_pages = pagination_total_pages(data)
          break if list.empty? || page >= total_pages || page >= MAX_PAGES

          page += 1
        end

        items
      end

      def pagination_total_pages(data)
        pagebar = data["pagebar"]
        return 0 unless pagebar.is_a?(Hash)

        pagebar["PageAll"].to_i
      end

      def hash_or_empty(value)
        value.is_a?(Hash) ? value : {}
      end

      def request(params)
        attempt = 0

        begin
          attempt += 1
          payload = parse_response(perform_request(params))
          code = payload["code"].to_i
          return payload if code.zero? || code == 200

          raise ApiError, "Z-Blog API error (code=#{payload["code"]}): #{payload["message"]}"
        rescue ApiError
          raise
        rescue StandardError => e
          close
          retry if attempt < MAX_REQUEST_ATTEMPTS

          raise ApiError, "Z-Blog API request failed: #{e.message}"
        end
      end

      def perform_request(params)
        uri = @api_uri.dup
        query = URI.encode_www_form(params)
        uri.query = [uri.query, query].compact.reject(&:empty?).join("&")

        http_request = Net::HTTP::Get.new(uri.request_uri)
        http_request["Accept"] = "application/json"
        http_request["User-Agent"] = "exyone-jekyll-build-fetcher/1.0"
        connection.request(http_request)
      end

      def connection
        return @http if @http&.started?

        http = Net::HTTP.new(@api_uri.host, @api_uri.port)
        http.use_ssl = @api_uri.scheme == "https"
        http.open_timeout = @timeout
        http.read_timeout = @timeout
        http.write_timeout = @timeout if http.respond_to?(:write_timeout=)
        http.start
        @http = http
      end

      def parse_response(response)
        unless response.is_a?(Net::HTTPSuccess)
          message = "HTTP #{response.code} #{response.message}"
          raise ApiError, message if response.is_a?(Net::HTTPClientError)

          raise message
        end

        payload = JSON.parse(response.body.to_s)
        raise "invalid JSON response: expected an object" unless payload.is_a?(Hash)

        payload
      rescue JSON::ParserError => e
        raise "invalid JSON response: #{e.message}"
      end
    end

    def fetch_remote(api_url: API_URL, per_page: PER_PAGE, timeout: TIMEOUT)
      options = { api_url: api_url, per_page: per_page, timeout: timeout }
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      posts, categories = parallel_tasks(
        options,
        ->(client) { client.fetch_posts },
        ->(client) { client.fetch_categories }
      )
      # tag/list requires an authenticated session on Z-Blog, while tag/get is
      # public, so collect the referenced tag ids from posts and fetch them
      # concurrently instead.
      tag_ids = posts.flat_map { |post| extract_tag_ids(post["Tag"]) }.uniq
      tags = fetch_tags_by_ids(tag_ids, options)

      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at
      Jekyll.logger.info "Z-Blog:", format(
        "fetched %d posts, %d categories, %d tags in %.2fs",
        posts.length, categories.length, tags.length, elapsed
      )

      { posts: posts, categories: categories, tags: tags }
    end

    def parallel_tasks(options, *tasks)
      threads = tasks.map do |task|
        Thread.new do
          Thread.current.report_on_exception = false
          client = ApiClient.new(**options)
          begin
            task.call(client)
          ensure
            client.close
          end
        end
      end

      results = []
      failure = nil
      threads.each do |thread|
        begin
          results << thread.value
        rescue StandardError => e
          failure ||= e
        end
      end
      raise failure if failure

      results
    end

    def fetch_tags_by_ids(ids, options)
      return {} if ids.empty?

      queue = Queue.new
      ids.each { |id| queue << id }
      worker_count = [ids.length, TAG_FETCH_CONCURRENCY].min
      worker_results = Array.new(worker_count) { {} }

      threads = Array.new(worker_count) do |index|
        Thread.new do
          Thread.current.report_on_exception = false
          client = ApiClient.new(**options)
          results = worker_results[index]
          begin
            loop do
              id = begin
                queue.pop(true)
              rescue ThreadError
                break
              end

              begin
                tag = client.fetch_tag(id)
                results[id] = tag if tag
              rescue StandardError => e
                Jekyll.logger.warn "Z-Blog:", "failed to load tag #{id}: #{e.message}"
              end
            end
          ensure
            client.close
          end
        end
      end
      threads.each(&:join)

      worker_results.each_with_object({}) { |results, merged| merged.merge!(results) }
    end

    class HtmlToMarkdown
      SKIPPED_TAGS = %w[head script style noscript template].freeze
      BLOCK_CHILD_TAGS = %w[p div blockquote pre table].freeze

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
          gutter_pre?(node) ? "" : "\n\n#{render_code_block(node)}\n\n"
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
        when *SKIPPED_TAGS
          ""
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
          gutter_pre?(node) ? "" : "\n\n#{render_code_block(node)}\n\n"
        when "table"
          render_table_block(node)
        when "hr"
          "\n\n---\n\n"
        when *SKIPPED_TAGS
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
        text.gsub(/[&<>]/, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;")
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
        text = code_text(node, code)
        language = detect_language(node, code)
        fenced_code(text, language)
      end

      def code_text(node, code)
        return code.text if code && !gutter_pre?(code)

        # Rouge line-number tables keep the gutter (numbers) in one <pre> and the
        # real source in the sibling .rouge-code cell; ignore the gutter.
        source_pre = node.at_css(".rouge-code pre") || node.at_css("pre:not(.lineno)")
        return source_pre.text if source_pre
        return node.text if node.name.downcase == "pre"

        node.at_css("pre")&.text || node.text
      end

      def gutter_pre?(node)
        pre = node.name.downcase == "pre" ? node : node.ancestors("pre").first
        return false unless pre

        classes = pre["class"].to_s.split
        return true if classes.include?("lineno") || classes.include?("gutter")

        parent = pre.parent
        return false unless parent&.element?

        parent_classes = parent["class"].to_s.split
        %w[td th].include?(parent.name.downcase) &&
          parent_classes.any? { |klass| klass.include?("gutter") || klass == "gl" }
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
          elsif child.element? && BLOCK_CHILD_TAGS.include?(child.name.downcase)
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
        rows = node.xpath("./thead/tr|./tbody/tr|./tfoot/tr|./tr").map do |row|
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

    class DocumentBuilder
      def initialize(site:, categories:, tags:)
        @site = site
        @categories = categories
        @tags = tags
        @converter = HtmlToMarkdown.new
        @used_slugs = {}
        @category_slugs = {}
        @tag_slugs = {}
      end

      def build(post)
        id = post["ID"].to_s
        timestamp = extract_timestamp(post)
        date = Time.at(timestamp).utc
        slug = unique_slug(BuildFetcher.slugify(post["Alias"], "post-#{id}"), id)
        body = prepare_body(post["Content"])
        data = build_data(post, timestamp, date, slug, body)

        create_document(date, slug, data, body)
      end

      private

      def extract_timestamp(post)
        timestamp = post["PostTime"].to_i
        timestamp = post["CreateTime"].to_i if timestamp <= 0
        timestamp = @site.time.to_i if timestamp <= 0
        timestamp
      end

      def prepare_body(content)
        protect_liquid(@converter.convert(content))
      end

      def build_data(post, timestamp, date, slug, body)
        data = {
          "title" => CGI.unescapeHTML(post["Title"].to_s),
          "date" => date.iso8601,
          "categories" => [category_slug(post)],
          "tags" => tag_slugs(post),
          "slug" => slug
        }
        data["math"] = true if math_used?(body)
        data["pin"] = true if post["IsTop"].to_i == 1

        update_time = post["UpdateTime"].to_i
        data["last_modified_at"] = Time.at(update_time).utc.iso8601 if update_time > timestamp
        data
      end

      def math_used?(body)
        body.include?("$$") || body.match?(/\$[^$\n]+\$/)
      end

      def category_slug(post)
        category_id = post["CateID"].to_s
        @category_slugs[category_id] ||= begin
          category = @categories[category_id]
          if category.is_a?(Hash)
            BuildFetcher.slugify(category["Alias"], "category-#{category_id}")
          else
            "uncategorized"
          end
        end
      end

      def tag_slugs(post)
        BuildFetcher.extract_tag_ids(post["Tag"]).map do |tag_id|
          @tag_slugs[tag_id] ||= begin
            tag = @tags[tag_id]
            alias_value = tag.is_a?(Hash) ? tag["Alias"] : nil
            BuildFetcher.slugify(alias_value, "tag-#{tag_id}")
          end
        end.uniq
      end

      def create_document(date, slug, data, body)
        # Use the regular Markdown post pipeline on the converted Markdown body.
        path = @site.in_source_dir("_posts", "#{date.strftime('%Y-%m-%d')}-#{slug}.md")
        document = Jekyll::Document.new(path, site: @site, collection: @site.posts)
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
        markdown.gsub(/\{\{|\{%/) do |delimiter|
          delimiter == "{{" ? '{{ "{{" }}' : '{{ "{%" }}'
        end
      end

      def unique_slug(slug, id)
        candidate = slug
        if @used_slugs.key?(candidate)
          candidate = "#{slug}-#{id}"
          suffix = 2
          while @used_slugs.key?(candidate)
            candidate = "#{slug}-#{id}-#{suffix}"
            suffix += 1
          end
        end

        @used_slugs[candidate] = true
        candidate
      end
    end

    class Generator < Jekyll::Generator
      safe true
      priority :highest

      def generate(site)
        Jekyll.logger.info "Posts:", "fetching remote posts from #{API_URL}"
        remote = fetch_posts

        builder = DocumentBuilder.new(
          site: site,
          categories: remote[:categories],
          tags: remote[:tags]
        )
        documents = remote[:posts].map { |post| builder.build(post) }

        # The Z-Blog site is the single source of truth: ignore any local _posts.
        site.posts.docs.replace(documents)
        site.posts.docs.sort!
        Jekyll.logger.info "Posts:", "loaded #{documents.length} remote posts"
      end

      private

      def fetch_posts
        BuildFetcher.fetch_remote(api_url: API_URL, per_page: PER_PAGE, timeout: TIMEOUT)
      end
    end
  end
end
