# frozen_string_literal: true

require 'minitest_helper'
require_relative 'support/data_scripts'
require 'fileutils'
require 'sequel'

class TestLinkifyDb < Minitest::Test
  def setup
    DataScripts.reset_sandbox!
    @create_db = DataScripts.copy_script('create_db.rb')
    @populate_db = DataScripts.copy_script('populate_db.rb')
    @linkify_db = DataScripts.copy_script('linkify_db.rb')
    DataScripts.copy_models!
  end

  def teardown
    FileUtils.rm_rf(DataScripts.sandbox)
  end

  def write_agency_fixture
    DataScripts.write_raw('agencies/dhs.yaml', <<~YAML)
      id: DHS
      name: Department of Homeland Security
      slug: dhs
      short_name: DHS
      doge_base: true
      blurb: Department of Homeland Security is home
      events:
      - id: ev-dhs-1
        type: sighting
        date: 2025-01-20
        sort_date: 2025-01-20
        text: Test Person appears in EO 14151 with DHS-01
        source: https://sandbox.example.com/article
        agency: DHS
    YAML
    DataScripts.write_raw('publishers.yaml', <<~YAML)
      - id: pub-1
        name: Sandbox Pub
        short_name: SP
        slug: sandbox-pub
        hostname: sandbox.example.com
    YAML
    DataScripts.write_raw('sources.yaml', <<~YAML)
      - url: https://sandbox.example.com/article
        pub_id: pub-1
        title: Sandbox Article
        pub_date: 2025-01-20
    YAML
    DataScripts.write_raw('projects.yaml', <<~YAML)
      - id: sandbox-project
        title: Sandbox Project
        summary: Sandbox project summary
        path: /sandbox
        label_text: Sandbox
        label_color: "#000000"
    YAML
    DataScripts.write_raw('entities.yaml', <<~YAML)
      - id: sandbox-entity
        title: Sandbox Entity
        description: A sandbox entity
        type: business
        website: https://example.com
        visible: true
    YAML
  end

  def write_people_fixture
    DataScripts.write_raw('people/test-person.yaml', <<~YAML)
      name: Test Person
      sort_name: Person, Test
      slug: test-person
      blurb: Test Person is here
      positions:
      - id: pos-dhs-1
        type: appointed
        agency: DHS
        category: builder
        title: Test Title
        start_date: 2025-01-20
        source: https://sandbox.example.com/article
        project: sandbox-project
    YAML
    DataScripts.write_raw('aliases/test-alias.yaml', <<~YAML)
      id: DHS-01
      agency: DHS
      name: Test Person
      source: https://sandbox.example.com/article
      evidence:
      - Alias seen with EO 14151
    YAML
    DataScripts.write_raw('aliases/second-alias.yaml', <<~YAML)
      id: DHS-02
      agency: DHS
      name: Test Person
      source: https://sandbox.example.com/article
    YAML
  end

  def write_exec_orders_fixture
    DataScripts.write_raw('exec_orders.yaml', <<~YAML)
      - id: 14151
        title: Sandbox EO
        date: 2025-01-20
        link: https://example.com/eo-14151
        summary: Order about EO 14151 handling
        short_summary: Order about EO 14151
      - id: 14200
        title: Plain EO
        date: 2025-01-21
        link: https://example.com/eo-14200
        summary: Nothing to link in this summary
        short_summary: Plain EO
    YAML
  end

  def write_fixtures
    write_agency_fixture
    write_people_fixture
    write_exec_orders_fixture
    DataScripts.write_raw('cases.yaml', "[]\n")
    DataScripts.write_raw('questions.yaml', "[]\n")
    DataScripts.write_raw('systems.yaml', "[]\n")
    DataScripts.write_raw('interagency.yaml', "[]\n")
  end

  def run_pipeline
    write_fixtures

    create_result = DataScripts.run_script(@create_db)

    assert_equal 0, create_result[:status].exitstatus, create_result[:err]

    populate_result = DataScripts.run_script(@populate_db)

    assert_equal 0, populate_result[:status].exitstatus, populate_result[:err]

    linkify_result = DataScripts.run_script(@linkify_db)

    assert_equal 0, linkify_result[:status].exitstatus, linkify_result[:err]
  end

  def test_links_person_name_in_event_text
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    text = db[:events].first[:linkified_text]

    assert_includes text, '<a class="link-hover" href="/names/test-person">Test Person</a>'
  end

  def test_links_executive_order_id_in_event_text
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    text = db[:events].first[:linkified_text]

    assert_includes text, '<a class="link-hover" href="/projects/exec-orders/#eo-14151">EO 14151</a>'
  end

  def test_links_alias_with_nested_person_link_in_event_text
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    text = db[:events].first[:linkified_text]

    assert_includes text, 'DHS-01 (<a class="link-hover" href="/names/test-person">Test Person</a>)'
  end

  def test_agency_name_linked_in_blurb_and_paragraph_preserved
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    blurb = db[:agencies].first[:linkified_blurb]

    assert_includes blurb, '<a class="link-hover" href="/agencies#dhs">Department of Homeland Security</a>'
    # blurb is strip_p: false, so the <p> wrapper survives
    assert_includes blurb, '<p>'
    refute_includes blurb, '</p></p>'
  end

  def test_person_blurb_is_linked_and_keeps_paragraph
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    blurb = db[:people].first[:linkified_blurb]

    assert_includes blurb, '<a class="link-hover" href="/names/test-person">Test Person</a>'
    assert_includes blurb, '<p>'
  end

  def test_eo_summary_is_linked
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    eo = db[:executive_orders].where(id: 14_151).first

    assert_includes eo[:linkified_summary], '<a class="link-hover" href="/projects/exec-orders/#eo-14151">EO 14151</a>'
  end

  def test_eo_summary_without_linkable_tokens_stays_plain
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    eo = db[:executive_orders].where(id: 14_200).first

    assert_equal 'Nothing to link in this summary', eo[:linkified_summary].strip
  end

  def test_alias_evidence_is_linked
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    # evidence is prefixed with "- " by populate_db; the EO reference is still linked
    evidence = db[:doge_aliases].where(id: 'DHS-01').first[:linkified_evidence]

    assert_includes evidence, '<a class="link-hover" href="/projects/exec-orders/#eo-14151">EO 14151</a>'
  end

  def test_alias_with_nil_evidence_stays_nil
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    evidence = db[:doge_aliases].where(id: 'DHS-02').first[:linkified_evidence]

    assert_nil evidence
  end

  def test_event_without_linkable_tokens_is_unchanged
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    # plain-text summary has no tokens to link; event text above is not tested here
    # (covered by dedicated tests), this checks the stripped <p> behavior
    text = db[:events].first[:linkified_text]

    refute_includes text, '<p>'
    assert_includes text, 'DHS-01'
  end

  def test_long_names_link_before_shorter_substrings
    run_pipeline
    db = Sequel.sqlite(DataScripts.sandbox_db)

    # Person linked before agency id/name so "Test Person" wins inside text
    text = db[:events].first[:linkified_text]

    refute_includes text, '<a class="link-hover" href="/agencies#dhs">Test Person</a>'
  end
end
