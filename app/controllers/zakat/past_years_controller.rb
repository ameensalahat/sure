class Zakat::PastYearsController < ApplicationController
  include ZakatGateable

  def show
    settings = Zakat::Settings.new(Current.user)
    return redirect_to(edit_zakat_settings_path) unless settings.enabled?

    @count = params[:years].presence&.to_i&.clamp(1, Zakat::PastYears::MAX_YEARS)
    @past_years = Zakat::PastYears.new(user: Current.user, family: Current.family, count: @count) if @count
  end
end
