# Every zakat page is a preview feature, shown only to users who set their religion to Islam
# on the Preferences page. Anyone else is sent to that page.
module ZakatGateable
  extend ActiveSupport::Concern

  included do
    before_action :require_preview_features!
    before_action :require_religion_islam!
  end

  private
    def require_religion_islam!
      return if Current.user&.religion_islam?

      respond_to do |format|
        format.html { redirect_to settings_preferences_path, alert: t("zakat.religion_required") }
        format.any { head :forbidden }
      end
    end
end
