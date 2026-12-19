# frozen_string_literal: true

require 'date'
require 'json'

##
# Turns one sweep of FetchCheck results into the weekly issue body.
#
# The issue carries its own state: each failing config's first failing day
# sits in a hidden comment, so the next sweep can tell how long it has been
# broken. Removal stays a human PR; the report only says what is due.
class FetchReport
  REMOVAL_AFTER_DAYS = 13 * 7
  STALE_AFTER_DAYS = 183
  STALE_REMOVAL_AFTER_DAYS = 365
  # Configs whose source publishes rarely by nature; never stale, still checked for failures.
  STALE_EXEMPT = {
    'orcid.org/works.yml' => "default record is ORCID's fictional test researcher; works end in 2012",
    'support.apple.com/exchange_repair.yml' => 'Apple adds repair programs rarely'
  }.freeze
  # Only says enhance would change nothing, which configs with enhance: false expect.
  IGNORED_WARNINGS = %w[enhance_no_op].freeze
  STATE_MARKER = /<!-- fetch-report-state (?<json>\{.*?\}) -->/m

  ##
  # @param previous_body [String, nil] last week's issue body
  # @return [Hash{String => Date}] failing config => first failing day
  def self.failing_since_from(previous_body)
    json = previous_body.to_s[STATE_MARKER, :json]
    return {} unless json

    JSON.parse(json).fetch('failing_since', {}).transform_values { |day| Date.iso8601(day) }
  rescue JSON::ParserError, Date::Error
    {}
  end

  ##
  # @param results [Array<FetchCheck::Result>]
  # @param failing_since [Hash{String => Date}]
  # @param today [Date]
  def initialize(results, failing_since:, today:)
    @results = results.sort_by(&:file_name)
    @today = today
    @failing_since = failing(@results).to_h do |result|
      [result.file_name, failing_since.fetch(result.file_name, today)]
    end
  end

  # @return [Boolean] whether a config is failing or has stopped publishing
  def actionable? = failing(@results).any? || stale.any?

  # @return [String] Markdown issue body, ending in the state comment
  def to_markdown
    [
      summary,
      section('Due for removal', due_lines, 'Failing for 13 weeks or more. Repair or remove each by PR.'),
      section('Failing', failing_lines, 'Counted toward removal from the date shown.'),
      section('Stale', stale_lines, 'No item newer than 6 months. Remove after 12 months without a new item.'),
      section('Stale-exempt', exempt_lines, 'Publishes rarely by nature. Not counted.'),
      section('Blocked on CI', blocked_lines, 'The site refused the runner. Not counted; check locally each quarter.'),
      section('Quality warnings', warning_lines, 'Reported by html2rss; not failures.'),
      state_comment
    ].compact.join("\n\n")
  end

  ##
  # GitHub Markdown table cells for the report: short, single-line, pipe-safe.
  module Table
    DETAIL_LIMIT = 120
    # "Html2rss::RequestService::RequestTimedOut: message" => class, message
    ERROR_LINE = /\A(?<error>(?:[A-Z]\w*::)*[A-Z]\w*): (?<message>.*)\z/m

    module_function

    # @return [Array<String>] header, divider and rows; empty when there are no rows
    def render(header, rows)
      return [] if rows.empty?

      [header, header.map { '---' }, *rows].map { |row| "| #{row.join(' | ')} |" }
    end

    # @return [Array(String, String)] short error class and a cell-safe, shortened message
    def error_and_detail(result)
      text = result.problems.join('; ')
      match = ERROR_LINE.match(text)
      error = match ? match[:error].delete_prefix('Html2rss::').delete_prefix('RequestService::') : '-'
      [error, cell(match ? match[:message] : text)]
    end

    # Drops request ids, rounds fractional seconds, truncates, then escapes for a table cell.
    def cell(text)
      text = text.gsub(/,?\s*request_id=[\w-]+/, '').gsub(/(\d+\.\d+) seconds/) do
        "#{Regexp.last_match(1).to_f.round} seconds"
      end
      text = text.gsub(/\s+/, ' ').strip
      text = "#{text[0, DETAIL_LIMIT - 3].rstrip}..." if text.length > DETAIL_LIMIT
      # Remote text must not add cells, open HTML comments (the state marker) or ping users.
      text.gsub('\\', '\\\\\\\\').gsub('|', '\\|').gsub('<', '&lt;').gsub('@', "@\u200B")
    end
  end

  private_constant :Table

  private

  def failing(results) = results.select { |result| result.status == :failed }

  def days_failing(result) = (@today - @failing_since.fetch(result.file_name)).to_i

  def stale = outdated.reject { |result| STALE_EXEMPT.key?(result.file_name) }

  def outdated
    @results.select do |result|
      result.status == :passed && result.newest_published_at &&
        (@today - result.newest_published_at.to_date).to_i > STALE_AFTER_DAYS
    end
  end

  def summary
    counts = @results.group_by(&:status).transform_values(&:size)
    tally = %i[passed failed blocked skipped].map { |status| "#{counts.fetch(status, 0)} #{status}" }
    "Checked #{@results.size} configs: #{tally.join(', ')}."
  end

  def section(title, lines, note)
    return if lines.empty?

    "## #{title} (#{lines.first.start_with?('| ') ? lines.size - 2 : lines.size})\n\n#{note}\n\n#{lines.join("\n")}"
  end

  def due_lines
    rows = failing(@results).select { |result| days_failing(result) >= REMOVAL_AFTER_DAYS }
                            .map { |result| [code(result), @failing_since.fetch(result.file_name)] }
    Table.render(%w[Config Since], rows)
  end

  def failing_lines
    rows = failing(@results).reject { |result| days_failing(result) >= REMOVAL_AFTER_DAYS }.map do |result|
      error, detail = Table.error_and_detail(result)
      [code(result), @failing_since.fetch(result.file_name), error, detail]
    end
    Table.render(%w[Config Since Error Detail], rows)
  end

  def stale_lines
    rows = stale.map do |result|
      newest = result.newest_published_at.to_date
      due = (@today - newest).to_i > STALE_REMOVAL_AFTER_DAYS ? ' (due for removal)' : ''
      [code(result), "#{newest}#{due}"]
    end
    Table.render(['Config', 'Newest item'], rows)
  end

  def exempt_lines
    outdated.filter_map do |result|
      reason = STALE_EXEMPT[result.file_name]
      "- `#{result.file_name}` newest item #{result.newest_published_at.to_date}: #{reason}" if reason
    end
  end

  def blocked_lines
    rows = @results.select { |result| result.status == :blocked }.map do |result|
      [code(result), Table.error_and_detail(result).last]
    end
    Table.render(%w[Config Detail], rows)
  end

  def warning_lines
    @results.filter_map do |result|
      warnings = result.quality_warnings - IGNORED_WARNINGS
      "- `#{result.file_name}`: #{warnings.join(', ')}" if result.status == :passed && warnings.any?
    end
  end

  def code(result) = "`#{result.file_name}`"

  def state_comment
    state = { failing_since: @failing_since.transform_values(&:iso8601) }
    "<!-- fetch-report-state #{JSON.generate(state)} -->"
  end
end
