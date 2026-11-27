# Exyone Blog

> Exyone's Home Page. Powered by [Jekyll](https://jekyllrb.com/).

## Features

- **Clean & Minimal:** Three-column layout with a classic minimalist card design.
- **Dark Mode:** Automatically switches between dark and light themes based on system preferences.
- **Responsive:** Adapts from three columns on desktop, to two columns on tablet, and one column on mobile.

## Quick Start

```bash
# Start local development server with hot reload
jekyll serve

# Build production-ready files
jekyll build
```

The production build will be generated in the `_site/` directory.

The browser bundle is maintained in the separate
[web-assets](https://github.com/exyonefs/web-assets) repository and served from
jsDelivr, so this repository only needs Jekyll/Bundler to build.

## Project Structure

```text
.
├── _data/          # Global data files
├── _includes/      # Template components
├── _layouts/       # Layout templates
├── _posts/         # Blog posts
├── _tabs/          # Standalone pages
├── assets/         # Static resources
│   ├── css/        # Stylesheets
│   ├── js/         # JavaScript files
│   └── lib/        # Vendored libraries
└── web-assets/     # Separate front-end repository, published via jsDelivr
```

## License

This project is licensed under the BSD 2-Clause License. See the [LICENSE](LICENSE) file for details.