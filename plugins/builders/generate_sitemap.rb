# frozen_string_literal: true

require 'cgi'
require 'time'

module Builders
  # Generates a standards-compliant sitemap.xml (absolute URLs, optional
  # lastmod) plus a robots.txt pointing at it, after the site has been written.
  #
  # Replaces the bridgetown-sitemap plugin, which generated relative URLs,
  # missed builder-generated collections (names, months), and included error
  # pages and non-page files (e.g. .js pages).
  class GenerateSitemap < SiteBuilder
    def build
      hook :site, :post_write do |site|
        resources = site.collections.values.select(&:write?)
                        .flat_map(&:resources)
                        .select { |resource| resource.write? && resource.data.sitemap != false }

        resources.sort_by! do |resource|
          resource.relative_url == '/' ? [0, ''] : [1, resource.relative_url]
        end

        urls = resources.map { |resource| url_entry(site, resource) }
        File.write(site.in_destination_dir('sitemap.xml'), xml_document(urls))
        File.write(site.in_destination_dir('robots.txt'), robots_txt(site))
      end
    end

    private

    def url_entry(_site, resource)
      entry = { loc: resource.absolute_url }
      lastmod = lastmod_for(resource)
      entry[:lastmod] = lastmod if lastmod
      entry
    end

    def lastmod_for(resource)
      format_lastmod(resource.data.last_modified_at || git_commit_date(resource) || generated_page_lastmod(resource))
    end

    def git_commit_date(resource)
      origin = resource.model.origin
      return nil unless origin.respond_to?(:url) && origin.url.scheme == 'repo'

      latest_commit_date([resource.path])
    end

    # Builder-generated pages (names, months) have no git path of their own, so
    # derive lastmod from the data files that feed them: conservative (any edit
    # to a contributing file counts) but never overstates freshness.
    def generated_page_lastmod(resource)
      files = source_files_for(resource)
      return nil if files.empty?

      latest_commit_date(files)
    end

    def source_files_for(resource)
      slug = resource.data.person_slug
      if slug
        files = [File.join('data', 'raw_data', 'people', "#{slug}.yaml")].select { |f| File.exist?(f) }
        person_file = files.first
        name = person_file && File.read(person_file)[/^name:\s*(.+)$/, 1]&.strip&.delete('"')
        files += data_files_mentioning(name) if name
        return files
      end

      match = resource.relative_url.match(%r{\A/timeline/(\d{4})/(\d{2})/})
      return [] unless match

      month_index["#{match[1]}-#{match[2]}"] || []
    end

    def data_files_mentioning(needle)
      event_data_file_contents.select { |_f, text| text.include?(needle) }.keys
    end

    def month_index
      @month_index ||= begin
        index = Hash.new { |hash, key| hash[key] = [] }
        event_data_file_contents.each do |file, text|
          text.scan(/date:\s*(\d{4})-(\d{2})/) do |year, month|
            key = "#{year}-#{month}"
            index[key] |= [file]
          end
        end
        index
      end
    end

    def event_data_file_contents
      @event_data_file_contents ||= event_data_files.to_h { |f| [f, File.read(f)] }
    end

    def event_data_files
      @event_data_files ||= Dir[File.join('data', 'raw_data', 'agencies', '*.yaml')] +
                            [File.join('data', 'raw_data', 'interagency.yaml')]
    end

    def latest_commit_date(files)
      quoted = files.uniq.map { |f| "\"#{f}\"" }.join(' ')
      output = `git log -1 --pretty="format:%cI" -- #{quoted} 2>/dev/null`.strip
      output unless output.empty?
    rescue StandardError
      nil
    end

    def format_lastmod(value)
      return nil if value.nil?

      time = case value
             when Time, DateTime
               value
             when Date
               value.to_time
             else
               Time.parse(value.to_s)
             end
      time.xmlschema
    rescue ArgumentError, TypeError
      nil
    end

    def xml_document(urls)
      lines = [
        %(<?xml version="1.0" encoding="UTF-8"?>),
        '',
        %(<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">)
      ]
      urls.each do |entry|
        lines << '  <url>'
        lines << %(    <loc>#{CGI.escapeHTML(entry[:loc])}</loc>)
        lines << %(    <lastmod>#{entry[:lastmod]}</lastmod>) if entry[:lastmod]
        lines << '  </url>'
      end
      lines << '</urlset>'
      "#{lines.join("\n")}\n"
    end

    def robots_txt(site)
      "Sitemap: #{site.config.url}/sitemap.xml\n"
    end
  end
end
