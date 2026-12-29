# frozen_string_literal: true

require 'bridgetown'
Bridgetown::Current.preloaded_configuration = Bridgetown.configuration
require 'bridgetown_sequel'
Bridgetown.load_tasks

# Run rake without specifying any command to execute a deploy build by default.
task default: :deploy

#
# Standard set of tasks, which you can customize if you wish:
#
desc 'Build the Bridgetown site for deployment'
task deploy: [:clean, 'frontend:build', 'data:deploy_db'] do
  Bridgetown::Commands::Build.start
end

desc 'Build the site in a test environment'
task :test_site do
  ENV['BRIDGETOWN_ENV'] = 'test'
  Bridgetown::Commands::Build.start
end

begin
  require 'minitest/test_task'
rescue LoadError
  # Test gems absent in production (BUNDLE_WITHOUT=development,test); skip the test task.
else
  # NOTE: this block runs at Rakefile load time — do not set ENV here.
  # test_prelude sets the env inside the test subprocess instead.
  Minitest::TestTask.create(:test) do |t| # add on to the test task
    t.warning = false
    t.test_prelude = %(ENV["BRIDGETOWN_ENV"] = "test")
  end
end

desc 'Runs the clean command'
task :clean do
  Bridgetown::Commands::Clean.start
end

namespace :frontend do
  desc 'Build the frontend with esbuild for deployment'
  task :build do
    # jit-refresh.css is gitignored; create it on every build so clean checkouts (CI/Render) can
    # resolve the `@import "jit-refresh.css"` in frontend/styles/index.css.
    sh 'touch frontend/styles/jit-refresh.css'
    sh 'yarn run esbuild'
    # esbuild exits 0 even when the PostCSS step fails and emits a stub CSS file —
    # refuse to ship an unstyled site
    largest_css = Dir.glob('output/_bridgetown/static/index.*.css').map { |f| File.size(f) }.max || 0
    abort "frontend:build emitted only #{largest_css}B of CSS (expected >50KB); aborting deploy" if largest_css < 50_000
  end

  desc 'Watch the frontend with esbuild during development'
  task :dev do
    sh 'yarn run esbuild-dev'
  rescue Interrupt
  end
end

#
# Add your own Rake tasks here! You can use `environment` as a prerequisite
# in order to write automations or other commands requiring a loaded site.
#
# task :my_task => :environment do
#   puts site.root_dir
#   automation do
#     say_status :rake, "I'm a Rake tast =) #{site.config.url}"
#   end
# end

SCRIPTS_DIR = 'data/scripts'

namespace :data do
  desc 'Delete the SQLite database'
  task :clean_db do
    sh 'rm -f data/doge.db'
  end

  desc 'Delete all the pregenerated API files'
  task :clean_api do
    sh 'rm -f src/api/**/*.json'
  end

  desc 'Clean all generated data files'
  task clean: %i[clean_db clean_api]

  desc 'Process and validate the documents YAML file'
  task :validate_documents_yaml do
    ruby "#{SCRIPTS_DIR}/validate_documents_yaml.rb"
  end

  desc 'Process and validate the sources and publisher YAML files'
  task :validate_sources_yaml do
    ruby "#{SCRIPTS_DIR}/validate_sources_yaml.rb"
  end

  desc 'Process and validate the events YAML file'
  task :validate_events_yaml do
    ruby "#{SCRIPTS_DIR}/validate_events_yaml.rb"
  end

  desc 'Process and validate the aliases YAML file'
  task :validate_aliases_yaml do
    ruby "#{SCRIPTS_DIR}/validate_aliases_yaml.rb"
  end

  desc 'Process and validate the people YAML file'
  task validate_people_yaml: 'validate_aliases_yaml' do
    ruby "#{SCRIPTS_DIR}/validate_people_yaml.rb"
  end

  desc 'Process and validate the systems YAML file'
  task validate_systems_yaml: 'validate_aliases_yaml' do
    ruby "#{SCRIPTS_DIR}/validate_systems_yaml.rb"
  end

  desc 'Process and validate the questions YAML file'
  task :validate_questions_yaml do
    ruby "#{SCRIPTS_DIR}/validate_questions_yaml.rb"
  end

  desc 'Validate all raw data YAML files'
  task validate: %i[validate_sources_yaml validate_aliases_yaml validate_documents_yaml validate_events_yaml
                    validate_people_yaml validate_systems_yaml validate_questions_yaml validate_schemas]

  desc 'Validate JSON Schema files and the YAML files that reference them'
  task :validate_schemas do
    ruby "#{SCRIPTS_DIR}/validate_json_schemas.rb"
  end

  desc 'Create an empty database for loading data'
  task :create_db do
    ruby "#{SCRIPTS_DIR}/create_db.rb"
  end

  desc 'Pull in data from the YAML files into the database'
  task :populate_db do
    ruby "#{SCRIPTS_DIR}/populate_db.rb"
    ruby "#{SCRIPTS_DIR}/linkify_db.rb"
  end

  task deploy_db: ['data:clean_db', 'data:create_db', 'data:populate_db']

  desc 'Cleans all generated data, recreates the DB and loads it with data'
  task rebuild_db: ['data:validate', 'data:clean_db', 'data:create_db', 'data:populate_db']
end

namespace :generate do
  desc 'The changes file'
  task :changed do
    ruby "#{SCRIPTS_DIR}/generate_changed.rb"
  end

  desc 'The CSV files'
  task :csv do
    ruby "#{SCRIPTS_DIR}/generate_csv_files.rb"
  end

  desc 'Run all generate tasks'
  task all: %i[csv]
end

desc 'Run generate tasks for the content'
task generate: 'generate:all'

desc 'Clean and regenerate all the pages'
task regenerate: ['data:rebuild_db', 'generate']

desc 'Record what has changed (slower to run)'
task changed: 'generate:changed'
