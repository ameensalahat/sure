class Zakat::SettingsController < ApplicationController
  before_action :require_preview_features!

  def edit
    @settings = Zakat::Settings.new(Current.user)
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

    # Only accounts the user owns can be marked, and a blank choice clears it.
    def settings_attributes
      owned_ids = Current.family.accounts.where(owner_id: Current.user.id).pluck(:id).map(&:to_s)
      metals = (settings_params[:accounts]&.to_h || {})
        .select { |id, metal| owned_ids.include?(id) && metal.present? }
        .transform_values { |metal| { "metal" => metal } }

      {
        "enabled" => settings_params[:enabled] == "1",
        "madhhab" => settings_params[:madhhab],
        "nisab_basis" => settings_params[:nisab_basis].presence,
        "zakat_date" => settings_params[:zakat_date].presence,
        "accounts" => metals
      }
    end
end
