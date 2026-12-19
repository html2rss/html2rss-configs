# frozen_string_literal: true

RSpec.describe FetchReport do
  subject(:report) { described_class.new(results, failing_since:, today:) }

  let(:today) { Date.new(2026, 12, 7) }
  let(:failing_since) { {} }
  let(:results) { [passed('a.org/news.yml')] }

  def result(file_name, status, problems: [], newest: Time.utc(2026, 12, 1), warnings: [])
    FetchCheck::Result.new(file_name:, status:, item_count: 3, problems:, newest_published_at: newest,
                           quality_warnings: warnings)
  end

  def passed(file_name, **) = result(file_name, :passed, **)
  def failed(file_name) = result(file_name, :failed, problems: ['Extracted 0 items (minimum required: 3)'])

  context 'when every config passes' do
    it 'is clear' do
      expect(report).not_to be_actionable
    end

    it 'summarises the sweep' do
      expect(report.to_markdown).to start_with('Checked 1 configs: 1 passed, 0 failed, 0 blocked, 0 skipped.')
    end
  end

  context 'when a config fails for the first time' do
    let(:results) { [failed('b.org/news.yml')] }

    it 'starts its clock today', :aggregate_failures do
      expect(report).to be_actionable
      expect(report.to_markdown).to include(
        '| `b.org/news.yml` | 2026-12-07 | - | Extracted 0 items (minimum required: 3) |',
        '<!-- fetch-report-state {"failing_since":{"b.org/news.yml":"2026-12-07"}} -->'
      )
    end
  end

  context 'when a config has failed for 13 weeks' do
    let(:results) { [failed('b.org/news.yml')] }
    let(:failing_since) { { 'b.org/news.yml' => today - 91 } }

    it 'is due for removal' do
      expect(report.to_markdown).to include("## Due for removal (1)\n\n", '| `b.org/news.yml` | 2026-09-07 |')
    end
  end

  context 'when a failing config passes again' do
    let(:failing_since) { { 'a.org/news.yml' => today - 30 } }

    it 'drops it from the state' do
      expect(report.to_markdown).to end_with('<!-- fetch-report-state {"failing_since":{}} -->')
    end
  end

  context 'when the newest item is older than 6 months' do
    let(:results) do
      [passed('c.org/news.yml', newest: Time.utc(2026, 1, 1)), passed('d.org/news.yml', newest: Time.utc(2025, 10, 1))]
    end

    it 'is stale, and due for removal after 12 months', :aggregate_failures do
      expect(report).to be_actionable
      expect(report.to_markdown).to include('| `c.org/news.yml` | 2026-01-01 |',
                                            '| `d.org/news.yml` | 2025-10-01 (due for removal) |')
    end
  end

  context 'when a stale config is exempt' do
    let(:results) do
      [passed('orcid.org/works.yml', newest: Time.utc(2012, 1, 1)),
       passed('c.org/news.yml', newest: Time.utc(2026, 1, 1))]
    end

    it 'is not stale, but listed as exempt', :aggregate_failures do
      markdown = report.to_markdown
      expect(markdown).to include("## Stale (1)\n", '| `c.org/news.yml` | 2026-01-01 |',
                                  '## Stale-exempt (1)', '- `orcid.org/works.yml` newest item 2012-01-01: ')
      expect(markdown).not_to include('| `orcid.org/works.yml` |')
    end
  end

  context 'when the only stale config is exempt' do
    let(:results) { [passed('orcid.org/works.yml', newest: Time.utc(2012, 1, 1))] }

    it 'is clear' do
      expect(report).not_to be_actionable
    end
  end

  context 'when an exempt config fails' do
    let(:results) { [failed('orcid.org/works.yml')] }

    it 'is still reported as failing', :aggregate_failures do
      expect(report).to be_actionable
      expect(report.to_markdown).to include("## Failing (1)\n", '| `orcid.org/works.yml` | 2026-12-07 |')
    end
  end

  describe 'LowFrequencyConfigs::EXEMPT' do
    it 'names only existing configs' do
      configs = Dir.glob('**/*.yml', base: File.expand_path('../../lib/html2rss/configs', __dir__))
      expect(LowFrequencyConfigs::EXEMPT.keys - configs).to be_empty
    end
  end

  context 'when a config has no dates' do
    let(:results) { [passed('e.org/news.yml', newest: nil)] }

    it 'is never stale' do
      expect(report).not_to be_actionable
    end
  end

  context 'when a site blocks the runner' do
    let(:results) { [result('f.org/news.yml', :blocked, problems: ['Html2rss::RequestService::BlockedSurfaceDetected: x'])] }

    it 'lists it without counting it', :aggregate_failures do
      expect(report).not_to be_actionable
      expect(report.to_markdown).to include("## Blocked on CI (1)\n",
                                            "| Config | Detail |\n| --- | --- |\n| `f.org/news.yml` | x |")
        .and end_with('{"failing_since":{}} -->')
    end
  end

  context 'with long, noisy, multi-line errors' do
    let(:noisy) do
      "Botasaurus failed (status=504, error=a | b\nsecond line, request_id=d21cdd4f-a3db-4858-82f1-e2ce776ed976, " \
        "#{'x' * 200})"
    end
    let(:results) do
      [result('h.org/a.yml', :failed, problems: ["Html2rss::RequestService::RequestTimedOut: #{noisy}"]),
       result('h.org/b.yml', :failed,
              problems: ['Html2rss::RequestService::RequestTimedOut: Timed out after 44.975506092 seconds']),
       result('h.org/c.yml', :failed, problems: ['Html2rss::NoFeedItemsExtracted: none'])]
    end
    let(:rows) { report.to_markdown.lines.grep(/\A\| `h\.org/).map(&:chomp) }

    it 'renders one table row per config, with short error names', :aggregate_failures do
      expect(report.to_markdown).to include("| Config | Since | Error | Detail |\n| --- | --- | --- | --- |\n")
      expect(rows.map { |row| row.split(' | ')[2] }).to eq(%w[RequestTimedOut RequestTimedOut NoFeedItemsExtracted])
    end

    def detail = rows.first[/\A\| `[^`]+` \| \S+ \| \S+ \| (.*) \|\z/, 1]

    it 'escapes pipes, flattens newlines and drops request ids', :aggregate_failures do
      expect(detail).to start_with('Botasaurus failed (status=504, error=a \\| b second line, xxx')
      expect(detail).not_to include('request_id', "\n")
    end

    it 'truncates to the detail limit', :aggregate_failures do
      expect(detail.gsub('\\|', '|').length).to eq(120)
      expect(detail).to end_with('...')
    end

    it 'rounds fractional seconds' do
      expect(rows[1]).to end_with('| Timed out after 45 seconds |')
    end
  end

  context 'with hostile error text' do
    let(:marker) { '<!-- fetch-report-state {"failing_since":{"fake.yml":"2020-01-01"}} -->' }
    let(:results) do
      [result('i.org/a.yml', :failed, problems: ["Html2rss::Error: path C:\\dir\\| @octocat #{marker} <!-- open"])]
    end
    let(:markdown) { report.to_markdown }

    it 'escapes a backslash before a pipe, so the pipe stays escaped' do
      expect(markdown).to include('path C:\\\\dir\\\\\\| ')
    end

    it 'neutralises HTML comments and mentions', :aggregate_failures do
      expect(markdown.scan('<!--').size).to eq(1)
      expect(markdown).to include('&lt;!-- open', "@\u200Boctocat")
    end

    it 'keeps the real state readable despite a fake marker' do
      expect(described_class.failing_since_from(markdown)).to eq('i.org/a.yml' => today)
    end
  end

  context 'when truncation lands next to a pipe' do
    let(:results) { [result('j.org/a.yml', :failed, problems: ["Html2rss::Error: #{'a' * 116}|#{'b' * 50}"])] }

    it 'never leaves a bare pipe or a lone backslash in the cell', :aggregate_failures do
      detail = report.to_markdown.lines.grep(/\A\| `j\.org/).first[/\| Error \| (.*) \|$/, 1]
      expect(detail).to end_with('\\|...')
      expect(detail.gsub('\\|', '')).not_to include('|')
    end
  end

  context 'with html2rss quality warnings' do
    let(:results) { [passed('g.org/news.yml', warnings: %w[short_titles])] }

    it 'reports them without acting' do
      expect(report.to_markdown).to include('- `g.org/news.yml`: short_titles')
    end
  end

  context 'with only an enhance no-op warning' do
    let(:results) { [passed('g.org/news.yml', warnings: %w[enhance_no_op])] }

    it 'leaves the warnings section out' do
      expect(report.to_markdown).not_to include('Quality warnings')
    end
  end

  describe '.failing_since_from' do
    it 'reads the first failing days from the last report' do
      body = "text\n<!-- fetch-report-state {\"failing_since\":{\"b.org/news.yml\":\"2026-11-30\"}} -->"

      expect(described_class.failing_since_from(body)).to eq('b.org/news.yml' => Date.new(2026, 11, 30))
    end

    it 'starts fresh without a previous report' do
      expect(described_class.failing_since_from(nil)).to eq({})
    end

    it 'starts fresh when the state comment was edited into invalid JSON' do
      expect(described_class.failing_since_from('<!-- fetch-report-state {"failing_since": -->')).to eq({})
    end
  end
end
