# A calculator for zakat on a harvest. Nothing is saved: the form sends the figures back to
# this page, which shows the result under the user's madhhab.
class Zakat::HarvestsController < ApplicationController
  include ZakatGateable

  def show
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t("zakat.nav"), zakat_path ], [ t("zakat.harvests.show.title"), nil ] ]
    @rule = Zakat::Madhhab.for(Zakat::Settings.new(Current.user).madhhab).harvest_rule
    @harvest = Zakat::Harvest.new(rule: @rule, **harvest_params.to_h.symbolize_keys)
    @calculated = params.key?(:harvest) && @harvest.valid?
  end

  private
    def harvest_params
      params.fetch(:harvest, {}).permit(:harvest_kg, :ownership_percent, :irrigation)
    end
end
