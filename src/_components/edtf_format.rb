# frozen_string_literal: true

require 'edtf'

# A class for formatting EDTF dates in standard ways
class EdtfFormat
  def initialize(date, format = :iso, filled = :none)
    @date = if date.is_a? String
              EDTF.parse(date)
            else
              date.nil? || date.is_a?(EDTF::Period) ? date : EDTF(date)
            end

    raise ArgumentError, "Format #{format} unknown" unless %i[compact compact_year iso].include?(format)

    @format = format
    @filled = filled
  end

  def fill?
    @filled == :filled
  end

  def display_exact(date = @date)
    date ||= @date
    case @format
    when :compact
      "#{'  ' if fill?}#{date.strftime('%-m/%d')}"
    when :compact_year
      "#{'  ' if fill?}#{date.strftime('%-m/%d/%y')}"
    when :iso
      "#{'  ' if fill?}#{date.strftime('%Y-%m-%d')}"
    end
  end

  def display_interval
    min_date = @date.begin
    max_date = @date.end
    return '' if min_date.nil? && max_date.nil?

    min_date ||= max_date
    max_date ||= min_date
    return display_exact(min_date) if min_date == max_date

    "#{display_exact(min_date)}–#{display_exact(max_date)}"
  end

  def display_unspecified
    raise 'Need to update display_unspecified!' unless @date.unspecified?(:day) && !@date.unspecified?(:month)

    humanized = "Sometime in #{@date.strftime('%b %Y')}"
    case @format
    when :compact
      "#{'  ' if fill?}<abbr title=\"#{humanized}\">#{@date.strftime('%-m/XX')}</abbr>"
    when :compact_year
      "#{'  ' if fill?}<abbr title=\"#{humanized}\">#{@date.strftime('%-m/XX/%y')}</abbr>"
    when :iso
      "#{'  ' if fill?}<abbr title=\"#{humanized}\">#{@date.strftime('%Y-%m-XX')}</abbr>"
    end
  end

  def display_approximate
    humanized = "On or around #{@date.strftime('%b %d, %Y')}"

    case @format
    when :compact
      "<abbr title=\"#{humanized}\">#{@date.strftime('c.%-m/%d')}</abbr>"
    when :compact_year
      "<abbr title=\"#{humanized}\">#{@date.strftime('c.%-m/%d/%y')}</abbr>"
    when :iso
      "<abbr title=\"#{humanized}\">c.#{@date}</abbr>"
    end
  end

  def display_uncertain
    humanized = "Possibly #{@date.strftime('%b %d, %Y')}"

    case @format
    when :compact
      "<abbr title=\"#{humanized}\">#{@date.strftime('%-m/%d?')}</abbr>"
    when :compact_year
      "<abbr title=\"#{humanized}\">#{@date.strftime('%-m/%d/%y?')}</abbr>"
    when :iso
      "<abbr title=\"#{humanized}\">#{@date}?</abbr>"
    end
  end

  def to_s
    return '' if @date.nil?

    if @date.is_a?(EDTF::Interval)
      display_interval
    elsif @date.approximate?
      display_approximate
    elsif @date.uncertain?(:day)
      display_uncertain
    elsif @date.unspecified?(:day) || @date.unspecified?(:month)
      display_unspecified
    else
      display_exact
    end
  end

  def render_in(_view_context)
    to_s
  end
end
