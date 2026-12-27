# frozen_string_literal: true

# Validates every YAML file in data/raw_data that declares a
# `# yaml-language-server: $schema=<path>` header against that JSON Schema,
# and meta-validates the schemas themselves. Business-logic validation
# (EDTF parsing, alias resolution, etc.) still lives in the other
# validate_*.rb scripts; this covers structure and types only.

require 'date'
require 'json'
require 'json_schemer'
require 'uri'
require 'yaml'

ROOT = File.expand_path('../..', __dir__)
SCHEMA_DIR = File.join(ROOT, 'data', 'schemas')
RAW_DATA_DIR = File.join(ROOT, 'data', 'raw_data')

schemas = {}
Dir[File.join(SCHEMA_DIR, '*.json')].each do |file|
  schemas[File.basename(file)] = JSON.parse(File.read(file))
end

failures = []

# 1. Meta-validate the schemas themselves
schemas.each_value do |schema|
  JSONSchemer.validate_schema(schema).each do |error|
    failures << "meta #{schema['title'] || schema['$id'] || 'schema'}: #{error['type']} - #{error['error']}"
  end
end

# Resolve relative $refs (e.g. "name.json") against the schema directory by basename.
ref_resolver = lambda do |uri|
  schemas[File.basename(URI.parse(uri.to_s).path)] or raise "Unknown schema reference: #{uri}"
end

validators = schemas.to_h do |name, schema|
  [name, JSONSchemer.schema(schema, base_uri: "https://schemas.doge.trk/#{name}", ref_resolver: ref_resolver)]
end

# YAML turns unquoted ISO dates into Date objects; schemas describe them as strings.
def normalize_dates(value)
  case value
  when Date, DateTime, Time then value.to_date.iso8601
  when Array then value.map { |v| normalize_dates(v) }
  when Hash then value.to_h { |k, v| [k, normalize_dates(v)] }
  else value
  end
end

checked = 0
skipped = []

Dir[File.join(RAW_DATA_DIR, '**', '*.yaml')].each do |file|
  relative = file.sub("#{ROOT}/", '')
  content = File.read(file)
  match = content.match(/^#\s*yaml-language-server:\s*\$schema=(\S+)\s*$/)
  unless match
    skipped << relative
    next
  end

  schema_name = File.basename(match[1])
  validator = validators[schema_name]
  if validator.nil?
    failures << "#{relative}: referenced schema not found: #{schema_name}"
    next
  end

  begin
    data = normalize_dates(YAML.unsafe_load(content))
  rescue StandardError => e
    failures << "#{relative}: YAML parse error: #{e.message}"
    next
  end

  checked += 1
  validator.validate(data).each do |error|
    location = error['data_pointer'] || ''
    failures << "#{relative}: #{error['type']} at #{location} - #{error['error']}"
  end
end

# warn "Meta-validated #{schemas.size} schemas, checked #{checked} data files."
# warn "Skipped #{skipped.size} files without a schema header: #{skipped.join(', ')}" unless skipped.empty?

if failures.any?
  warn failures.join("\n")
  abort "JSON Schema validation failed with #{failures.size} error(s)."
end

# warn 'All YAML files are valid against their JSON schemas.'
