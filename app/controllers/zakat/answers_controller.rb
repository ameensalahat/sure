class Zakat::AnswersController < ApplicationController
  before_action :require_preview_features!
  before_action :require_non_guest!
  before_action :require_zakat_enabled!

  # Saves the whole review (or a single question) in one call.
  def update
    questions.save!(review_params.fetch(:answers, {}).to_h)
    session[:zakat_reviewed] = true # the zakat page shows the rest for this visit

    redirect_to zakat_path, notice: t(".success")
  rescue ArgumentError
    redirect_to zakat_path, alert: t(".invalid")
  end

  private
    def settings
      @settings ||= Zakat::Settings.new(Current.user)
    end

    def require_zakat_enabled!
      redirect_to edit_zakat_settings_path unless settings.enabled?
    end

    # Only accounts the user owns or holds a share of.
    def questions
      accounts = Zakat::Ownership.new(user: Current.user, family: Current.family).accounts
      Zakat::Questions.new(user: Current.user, family: Current.family, accounts: accounts, settings: settings)
    end

    def review_params
      params.fetch(:zakat_review, {}).permit(answers: {})
    end
end
