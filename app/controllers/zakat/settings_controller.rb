class Zakat::SettingsController < ApplicationController
  before_action :require_preview_features!

  def edit
    @settings = Zakat::Settings.new(Current.user)
    if @settings.zakat_date.blank?
      @suggestion = Zakat::FirstZakatDate.new(user: Current.user, family: Current.family, settings: @settings).suggestion
    end
    @metal_accounts = Current.family.accounts.visible
      .where(owner_id: Current.user.id, accountable_type: "OtherAsset")
      .order(:name)
  end

  def update
    attributes = settings_attributes

    begin
      Zakat::Settings.new(Current.user).update!(attributes)
    rescue ArgumentError => e
      return redirect_to edit_zakat_settings_path, alert: t(".invalid", error: e.message)
    end

    redirect_to zakat_path, notice: t(".success")
  end

  private
    def settings_params
      params.require(:zakat_settings).permit(:enabled, :madhhab, :nisab_basis, :zakat_date, accounts: {})
    end

    # A blank choice unmarks the account; Zakat::Settings ignores accounts
    # the user doesn't own.
    def settings_attributes
      metals = (settings_params[:accounts]&.to_h || {})
        .transform_values { |metal| { "metal" => metal.presence } }

      {
        "enabled" => settings_params[:enabled] == "1",
        "madhhab" => settings_params[:madhhab],
        "nisab_basis" => settings_params[:nisab_basis].presence,
        "zakat_date" => settings_params[:zakat_date].presence,
        "accounts" => metals
      }
    end
end
