class Zakat::AnswersController < ApplicationController
  before_action :require_preview_features!
  before_action :require_non_guest!
  before_action :require_zakat_enabled!

  def update
    answer = params.require(:zakat_answer)
    key = Zakat::Questions.key_for(answer[:question_key]) or raise ArgumentError, "unknown question"
    value = answer[:value].to_s
    raise ArgumentError, "invalid answer" unless value.empty? || Zakat::Questions.valid_answer?(key, value)

    description = value == "other" ? answer[:description].to_s : ""
    raise ArgumentError, "description too long" if description.length > Zakat::Settings::MAX_ANSWER_LENGTH

    account = answerable_account(answer[:account_id])
    security = held_security(account, answer[:security_id])

    settings.answer!(key, account: account, security: security, value: value)
    settings.answer!(Zakat::Questions::DESCRIPTION_KEY, account: account, value: description) if key == :other_asset_kind

    redirect_to zakat_path, notice: t(".success")
  rescue ActiveRecord::RecordNotFound, ArgumentError
    redirect_to zakat_path, alert: t(".invalid")
  end

  private
    def settings
      @settings ||= Zakat::Settings.new(Current.user)
    end

    def require_zakat_enabled!
      redirect_to edit_zakat_settings_path unless settings.enabled?
    end

    # Only an account the user owns or holds a share of.
    def answerable_account(id)
      Zakat::Ownership.new(user: Current.user, family: Current.family).accounts
        .find { |account| account.id == id.to_s } or raise ActiveRecord::RecordNotFound
    end

    def held_security(account, security_id)
      return nil if security_id.blank?

      Security.where(id: account.holdings.select(:security_id)).find(security_id)
    end
end
