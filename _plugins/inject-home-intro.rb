# frozen_string_literal: true
#
# Inject the custom home intro into jekyll-theme-chirpy's home layout

Jekyll::Hooks.register :pages, :post_render do |page|
  pager = page.pager
  next unless pager&.page == 1
  next unless page.url == "/"

  site = page.site
  payload = {
    "site" => site.site_payload["site"],
    "page" => page.to_liquid,
    "paginator" => pager.to_liquid
  }

  context = Liquid::Context.new(payload, {}, { site: site, page: page.to_liquid })
  intro = Liquid::Template.parse('{% include home-intro.html %}').render!(context)

  anchor = '<div id="post-list"'
  page.output = page.output.sub(anchor) { "#{intro}\n#{anchor}" }
end
