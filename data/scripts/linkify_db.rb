# frozen_string_literal: true

require 'date'
require 'yaml'
require 'fileutils'
require 'edtf-humanize'
require 'kramdown'

require 'sequel'
DB_PATH = File.join(File.dirname(__FILE__), '..', 'doge.db')
DB = Sequel.sqlite(DB_PATH)

require 'require_all'
require_all File.join(File.dirname(__FILE__), '..', '..', 'models')

def internal_link(url, display)
  "<a class=\"link-hover\" href=\"#{url}\">#{display}</a>"
end

# Compile a category's [literal, regexp, replacement] triples into one
# alternation regex plus a literal => replacement lookup. Alternatives are
# ordered longest-literal-first so the longest match wins at each position.
# Matched text always equals the literal (all patterns are literal-escapes
# with word boundaries/lookaheads), so the map lookup is exact.
def compile_linkers(triples)
  map = {}
  alts = []
  triples.sort_by { |lit, _re, _rep| -lit.length }.each do |lit, re, rep|
    next if map.key?(lit)

    map[lit] = rep
    alts << re.source
  end
  return [nil, map] if alts.empty?

  [Regexp.new(alts.map { |src| "(?:#{src})" }.join('|')), map]
end

# Build matchers ONCE, one combined regex per category (was: one regex per
# name, applied sequentially — O(names) scans per field). Longest token first
# so longer names win over substrings, preserving longest-match semantics.
# Tokens are Regexp.escape'd so names with regex metacharacters (`.`, `+`, etc.)
# match literally instead of breaking the pattern.
def build_linkers
  eo = ExecutiveOrder.all.map do |eo|
    ["EO #{eo.id}", Regexp.new("\\bEO #{Regexp.escape(eo.id.to_s)}\\b"),
     internal_link("/projects/exec-orders/#eo-#{eo.id}", "EO #{eo.id}")]
  end
  people = Person.all.map do |p|
    [p.name, Regexp.new("\\b#{Regexp.escape(p.name)}\\b"), internal_link(p.page_url, p.name)]
  end
  agencies = Agency.where(linkify: true).all.flat_map do |a|
    [
      [a.id, Regexp.new("\\b#{Regexp.escape(a.id)}(?=[\\s.,!])"), internal_link(a.page_url, a.id)],
      [a.name, Regexp.new("\\b#{Regexp.escape(a.name)}\\b"), internal_link(a.page_url, a.name)]
    ]
  end
  people_by_name = Person.all.to_h { |p| [p.name, p] }
  aliases = DogeAlias.where(name: people_by_name.keys).filter_map do |a|
    person = people_by_name[a.name]
    next unless person

    [a.id, Regexp.new("\\b#{Regexp.escape(a.id)}\\b"), "#{a.id} (#{internal_link(person.page_url, person.name)})"]
  end

  {
    eo: compile_linkers(eo),
    people: compile_linkers(people),
    agencies: compile_linkers(agencies),
    aliases: compile_linkers(aliases)
  }
end

LINKERS = build_linkers.freeze

def linkify_text(text, strip_p: true)
  return nil if text.nil?

  out = text.dup
  %i[eo people agencies aliases].each do |cat|
    re, map = LINKERS[cat]
    out.gsub!(re) { map[Regexp.last_match(0)] } if re
  end

  out = Kramdown::Document.new(out).to_html
  out.gsub!(%r{</?p>}, '') if strip_p

  out
end

# Work items: [table_key, record_key, column, raw_text, strip_p]. Values are
# computed in-process, then applied in one transaction.
ITEMS = [].freeze
ExecutiveOrder.all.each { |eo| ITEMS << [:executive_orders, eo.id, 'linkified_summary', eo.summary, true] }
Event.all.each          { |e|  ITEMS << [:events, e.id, 'linkified_text', e.text, true] }
Agency.all.each         { |a|  ITEMS << [:agencies, a.id, 'linkified_blurb', a.blurb, false] }
Person.all.each         { |p|  ITEMS << [:people, p.name, 'linkified_blurb', p.blurb, false] }
DogeAlias.all.each      { |a|  ITEMS << [:doge_aliases, a.id, 'linkified_evidence', a.evidence, true] }

def compute_all(items)
  items.map { |table, key, field, text, strip_p| [table, key, field, linkify_text(text, strip_p: strip_p)] }
end

# Serial on purpose: forking the workers was measured at ~0.27s saved, not
# worth the sqlite/fork complications.
results = compute_all(ITEMS)

# Dataset updates, not model .update — skips auto_validations on every row
# (these fields are machine-generated; validating them again is wasted work).
DB.transaction do
  results.each do |table, key, field, value|
    key_col = table == :people ? :name : :id
    DB[table].where(key_col => key).update(field => value)
  end
end
