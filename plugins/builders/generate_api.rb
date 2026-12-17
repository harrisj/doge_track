# frozen_string_literal: true

require 'json'

module Builders
  # Save out a static API
  class GenerateAPI < SiteBuilder
    def api_path(path)
      "https://dogetrack.info/api/#{path}"
    end

    def source_record(source)
      {
        url: source.url,
        title: source.title,
        pub_date: source.pub_date,
        publisher: source.publisher.name,
        short_publisher: source.publisher.short_name
      }
    end

    def agency_ref(agency)
      {
        id: agency.id,
        name: agency.name,
        short_name: agency.short_name,
        parent_id: agency.parent_id,
        slug: agency.slug,
        path: api_path("agencies/#{agency.slug}.json")
      }
    end

    def person_ref(person)
      {
        name: person.name,
        sort_name: person.sort_name,
        slug: person.slug,
        path: api_path("people/#{person.slug}.json")
      }
    end

    def alias_ref(doge_alias)
      {
        id: doge_alias.id,
        person: doge_alias.person ? person_ref(doge_alias.person) : nil
      }
    end

    def project_ref(project)
      {
        id: project.id,
        title: project.title,
        path: api_path("projects/#{project.id}.json")
      }
    end

    def project_record(project)
      project.to_hash
    end

    def affiliation_record(affiliation)
      out = affiliation.to_hash
      out[:entity] = affiliation.entity.to_hash
      out
    end

    def entity_ref(entity)
      out = entity.to_hash
      out[:path] = api_path("entities/#{entity.id}.json")
      out
    end

    def entity_record(entity)
      out = entity.to_hash
      out[:affiliations] = entity.affiliations.map(&:to_hash)
      out
    end

    def access_record(system_role, include_person: true, include_agency: true, include_system: true)
      out = system_role.to_hash.except(:name, :govt_system_id, :agency_id)
      out[:person] = person_ref(system_role.person) if include_person && system_role.person
      out[:agency] = agency_ref(system_role.agency) if include_agency && system_role.agency
      out[:sources] = system_role.sources.map { |src| source_record(src) } if system_role.sources.any?
      if include_system && system_role.govt_system
        out[:system] =
          system_record(system_role.govt_system, include_roles: false)
      end

      out
    end

    def system_record(govt_system, include_agency: true, include_roles: true)
      out = govt_system.to_hash.except(:agency_id)
      out[:projects] = govt_system.projects.map { |p| project_ref(p) }
      out[:agency] = agency_ref(govt_system.agency) if include_agency && govt_system.agency

      if include_roles && govt_system.system_roles.any?
        out[:access] = govt_system.system_roles.map do |r|
          access_record(r, include_system: false)
        end
      end

      out
    end

    def event_record(event)
      {
        id: event.id,
        type: event.type,
        date: event.date,
        sort_date: event.date,
        text: event.text,
        fuzz: event.fuzz,
        comment: event.comment,
        case_no: event.case_no,
        agencies: event.agencies.map { |a| agency_ref(a) },
        sources: event.sources.map { |src| source_record(src) },
        people: event.people.map { |p| person_ref(p) },
        projects: event.projects.map { |p| project_ref(p) },
        aliases: event.doge_aliases.map { |a| alias_ref(a) }
      }
    end

    def position_record(position)
      out = position.to_hash.except(:agency, :from_agency, :name)
      out[:agency] = agency_ref(position.agency)
      out[:from_agency] = position.from_agency ? agency_ref(position.from_agency) : nil
      out[:person] = position.person ? person_ref(position.person) : nil
      out[:sources] = position.sources.map { |src| source_record(src) }
      out
    end

    def generate_agencies_json
      file = site.in_destination_dir('api', 'agencies.json')
      agencies = Agency.eager(positions: [:agency, :from_agency, { sources: :publisher }]).order_by(:id).all
      doge_base_ids = Agency.select(:id).where(doge_base: true).map(&:id)

      # Fetch each agency's events once instead of once per output file
      events_by_agency = agencies.to_h { |a| [a.id, a.all_events] }

      out = agencies.map do |a|
        h = agency_ref(a)
        h[:num_events] = events_by_agency[a.id].size
        h[:num_positions] = a.positions.count
        h[:num_doge] = a.positions.count { |p| doge_base_ids.include?(p.agency_id) || p.doge_alias_id }
        h
      end

      File.write(file, JSON.generate(out))

      # Now write each agency
      agencies.each do |a|
        h = agency_ref(a)
        h[:events] = events_by_agency[a.id].map { |e| event_record(e) }
        h[:positions] = a.positions.map { |p| position_record(p) }
        h[:details_from] = a.details_from.map { |p| position_record(p) }
        h[:systems] = a.all_systems.map do |govt_system|
          s = system_record(govt_system, include_roles: false, include_agency: false)
          # Need to do this instead of all roles for a system because of SSP and SaaS services
          s[:access] = govt_system.system_roles.map do |x|
            access_record(x, include_system: false, include_agency: false)
          end
          s
        end

        file = site.in_destination_dir('api', 'agencies', "#{a.slug}.json")
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, JSON.generate(h))
      end
    end

    def generate_people_json
      file = site.in_destination_dir('api', 'people.json')
      people = Person.eager(
        :doge_aliases,
        { events: [:agencies, :people, :doge_aliases, :projects, { sources: :publisher }] },
        { positions: [:agency, :from_agency, { sources: :publisher }] },
        affiliations: :entity,
        system_roles: [:person, :agency, :govt_system, { sources: :publisher }]
      ).order_by('sort_name').all

      out = people.map do |person|
        h = person_ref(person)
        h[:skill] = person.skill
        h[:govt_start_date] = person.positions.any? ? person.positions.first.start_date : nil
        h[:govt_exit_date] = person.govt_exit_date
        h[:num_events] = person.events.count
        h[:num_positions] = person.positions.count
        h[:agencies] = person.positions.map(&:agency).uniq.map { |a| agency_ref(a) }
        h[:systems_accessed] = person.system_roles.map { |r| access_record(r, include_person: false) }
        h
      end

      File.write(file, JSON.generate(out))

      people.each do |person|
        h = person.to_hash
        h[:aliases] = person.doge_aliases.map(&:id)
        h[:events] = person.events.map { |e| event_record(e) }
        h[:positions] = person.positions.map { |p| position_record(p) }
        h[:systems_accessed] = person.system_roles.map { |r| access_record(r) }
        h[:affiliations] = person.affiliations.map { |a| affiliation_record(a) }

        file = site.in_destination_dir('api', 'people', "#{person.slug}.json")
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, JSON.generate(h))
      end
    end

    def generate_events_json
      events = Event.eager(:agencies, :people, :doge_aliases, :projects, sources: :publisher).order_by('date').all

      out = events.map do |event|
        h = event.to_hash
        h[:people] = event.people.map { |p| person_ref(p) }
        h[:agencies] = event.agencies.map { |a| agency_ref(a) }
        h[:doge_aliases] = event.doge_aliases.map { |a| alias_ref(a) }
        h[:sources] = event.sources.map { |src| source_record(src) }

        # by_month_key = date.strftime("%Y-%m")
        # by_month[by_month_key] ||= []
        # by_month[by_month_key] << h

        h
      end

      file = site.in_destination_dir('api', 'events.json')
      FileUtils.mkdir_p(File.dirname(file))
      File.write(file, JSON.generate(out))

      events.each_with_index do |event, i|
        file = site.in_destination_dir('api', 'events', "#{event.id}.json")
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, JSON.generate(out[i]))
      end
    end

    def generate_doge_aliases_json
      aliases = DogeAlias.eager(:agency, :person).order_by('id').all

      out = aliases.map do |doge_alias|
        h = doge_alias.to_hash.except(:linkified_evidence, :name, :agency_id)
        h[:evidence] = h[:evidence].split("\n").map { |x| x.gsub(/^- /, '') }
        h[:person] = doge_alias.person ? person_ref(doge_alias.person) : nil
        h[:agency] = agency_ref(doge_alias.agency)

        h
      end

      file = site.in_destination_dir('api', 'aliases.json')
      File.write(file, JSON.generate(out))
    end

    def generate_systems_json
      systems = GovtSystem.eager(:agency, :projects,
                                 system_roles: [:person, :agency, { sources: :publisher }]).all
      out = systems.map { |x| system_record(x) }

      file = site.in_destination_dir('api', 'systems.json')
      File.write(file, JSON.generate(out))

      systems.each do |x|
        file = site.in_destination_dir('api', 'systems', "#{x.id}.json")
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, JSON.generate(system_record(x)))
      end
    end

    def generate_index_json
      out = {
        name: 'DOGE Track API',
        collections: {
          agencies: { path: api_path('agencies.json'), count: Agency.count },
          people: { path: api_path('people.json'), count: Person.count },
          events: { path: api_path('events.json'), count: Event.count },
          systems: { path: api_path('systems.json'), count: GovtSystem.count },
          projects: { path: api_path('projects.json'), count: Project.count },
          entities: { path: api_path('entities.json'), count: Entity.count },
          aliases: { path: api_path('aliases.json'), count: DogeAlias.count }
        }
      }

      file = site.in_destination_dir('api', 'index.json')
      FileUtils.mkdir_p(File.dirname(file))
      File.write(file, JSON.generate(out))
    end

    def generate_projects_json
      file = site.in_destination_dir('api', 'projects.json')
      projects = Project.order(:id).eager(
        events: [:agencies, :people, :doge_aliases, :projects, { sources: :publisher }],
        govt_systems: [:agency, :projects, { system_roles: [:person, :agency, { sources: :publisher }] }]
      ).all

      out = projects.map do |project|
        out = project_ref(project)
        out[:num_events] = project.events.count
        out[:num_systems] = project.govt_systems.count
        out
      end

      File.write(file, JSON.generate(out))

      projects.each do |project|
        file = site.in_destination_dir('api', 'projects', "#{project.id}.json")
        out = project_record(project)
        out[:events] = project.events.map { |e| event_record(e) }
        out[:systems] = project.govt_systems.map { |s| system_record(s) }
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, JSON.generate(out))
      end
    end

    def generate_entities_json
      file = site.in_destination_dir('api', 'entities.json')
      entities = Entity.eager_graph(:affiliations).all

      out = entities.map do |entity|
        entity_ref(entity)
      end

      File.write(file, JSON.generate(out))

      entities.each do |entity|
        file = site.in_destination_dir('api', 'entities', "#{entity.id}.json")
        out = entity_record(entity)
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, JSON.generate(out))
      end
    end

    # Each API section is independent (read-only DB, disjoint output files),
    # so generate them in forked workers. Falls back to serial on platforms
    # without fork(2). Workers exit without running at_exit hooks.
    API_JOBS = %i[
      generate_agencies_json
      generate_people_json
      generate_events_json
      generate_systems_json
      generate_doge_aliases_json
      generate_projects_json
      generate_entities_json
      generate_index_json
    ].freeze

    def build
      hook :site, :post_write do |_|
        if Process.respond_to?(:fork)
          # Disconnect before forking so children don't inherit a usable
          # handle to the parent's SQLite connection; they reconnect lazily.
          Sequel::Model.db.disconnect
          pids = API_JOBS.to_h do |job|
            pid = fork do
              send(job)
              exit!(0)
            rescue StandardError => e
              warn "#{job} failed: #{e.class}: #{e.message}\n#{Array(e.backtrace).first(10).join("\n")}"
              exit!(1)
            end
            [job, pid]
          end
          failed = pids.filter_map do |job, pid|
            _, status = Process.wait2(pid)
            job unless status.success?
          end
          raise "API generation failed: #{failed.join(', ')}" if failed.any?
        else
          API_JOBS.each { |job| send(job) }
        end
      end
    end
  end
end
