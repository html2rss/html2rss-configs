<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://html2rss.github.io/brand/wordmark-on-dark.svg">
  <img alt="html2rss" src="https://html2rss.github.io/brand/wordmark-on-light.svg" height="48">
</picture>

# html2rss-configs

The curated YAML feed configs for [html2rss](https://github.com/html2rss/html2rss), published as the `html2rss-configs` gem.

## Who this is for

- **Contributors and maintainers:** add or repair a config in `lib/html2rss/configs/`. This is the right repo.
- **Feed readers:** browse the [feed directory](https://html2rss.github.io/feed-directory) instead.
- **Custom feeds for one site:** use [html2rss-web](https://github.com/html2rss/html2rss-web) (Customize) first. Write a YAML config only when that does not work.

## Quick start (first PR)

```bash
bin/setup   # Ruby and Node dependencies; `make lint` also needs yamllint

# Validate every config with the runtime validator
make validate

# Run the generated tests for one config, or one domain
make test-config CONFIG=reddit.com/subreddit.yml
make test-domain DOMAIN=reddit.com
```

To add a config:

1. Create `lib/html2rss/configs/<registrable-domain>/<name>.yml` (for example `bbc.co.uk/`).
2. Set top-level `directory.topics` (non-empty) and `directory.title`.
3. Run `make validate`, then the tests above. Tests are generated per config; no spec file is needed.

Parameterized configs (`%<param>s` placeholders) need a `parameters` section with defaults. See [Dynamic Parameters](https://html2rss.github.io/ruby-gem/guides/dynamic-parameters/).

## Documentation

- [Contributing guide](https://html2rss.github.io/get-involved/contributing)
- [Creating custom feeds](https://html2rss.github.io/creating-custom-feeds/)
- [Selectors reference](https://html2rss.github.io/ruby-gem/reference/selectors/)
- [CLI reference](https://html2rss.github.io/ruby-gem/reference/cli-reference/)
- [Feed directory](https://html2rss.github.io/feed-directory)

## Contributing

New here? Start at [Development setup](https://html2rss.github.io/get-involved/development-setup/): clone the workspace, run `make bootstrap` and `make doctor`.

Read [AGENTS.md](AGENTS.md) for the config rules and the full quality gate. Before you open a PR, run:

```bash
make ready
```

Questions go to [GitHub Discussions](https://github.com/orgs/html2rss/discussions). To request a site without writing a config, open a ["Suggest a site"](https://github.com/html2rss/html2rss-configs/issues/new?template=suggest_site.yml) issue.

## License

[MIT](LICENSE)
