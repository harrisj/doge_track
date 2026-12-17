# frozen_string_literal: true

module Builders
  # Save out a static page per person
  class GenerateNamePages < SiteBuilder
    def build
      Person.each do |person|
        add_resource :names, "#{person.slug}.md" do
          layout :page
          title person.name
          person_slug person.slug
          content "{%@ 'person_page', person: Person.where(slug: data.person_slug).first %}"
        end
      end
    end
  end
end
