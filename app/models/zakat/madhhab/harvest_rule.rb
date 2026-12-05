module Zakat
  module Madhhab
    # A madhhab's rule for zakat on a harvest: the share of the crop due for each way the land
    # was watered, and the nisab in kilograms (nil: any amount is zakatable).
    HarvestRule = Data.define(:rates, :nisab_kg, :evidence) do
      def irrigations = rates.keys
      def rate_for(irrigation) = rates.fetch(irrigation.to_s)
    end
  end
end
