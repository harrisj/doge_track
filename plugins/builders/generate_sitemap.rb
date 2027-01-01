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
      format_lastmod(resource.data.last_modified_at || git_commit_date(resource))
    end

    def git_commit_date(resource)
      origin = resource.model.origin
      return nil unless origin.respond_to?(:url) && origin.url.scheme == 'repo'

      output = `git log -1 --pretty="format:%cI" -- "#{resource.path}" 2>/dev/null`.strip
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
