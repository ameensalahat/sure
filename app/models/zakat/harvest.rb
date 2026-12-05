module Zakat
  # Zakat on one harvest, worked out on the spot and not saved: the user's share of the crop in
  # kilograms times the madhhab's rate for how the land was watered. It is paid from the crop at
  # harvest, so it has no hawl and is not part of Zakat::Calculator.
  class Harvest
    include ActiveModel::Model
    include ActiveModel::Attributes

    MAX_KG = 1_000_000_000

    attribute :harvest_kg, :decimal
    attribute :ownership_percent, :decimal, default: 100
    attribute :irrigation, :string

    attr_reader :rule

    validates :harvest_kg, numericality: { greater_than: 0, less_than_or_equal_to: MAX_KG }
    validates :ownership_percent, numericality: { greater_than: 0, less_than_or_equal_to: 100 }
    validate :irrigation_known

    def initialize(rule:, **attributes)
      @rule = rule
      super(**attributes)
    end

    def share_kg = (harvest_kg * ownership_percent / 100).round(3)
    def rate = rule.rate_for(irrigation)
    def below_nisab? = rule.nisab_kg.present? && share_kg < rule.nisab_kg
    def due_kg = below_nisab? ? BigDecimal(0) : (share_kg * rate).round(3)

    private
      def irrigation_known
        errors.add(:irrigation, :inclusion) unless rule.irrigations.include?(irrigation)
      end
  end
end
