require "rails_helper"

RSpec.describe DashboardsHelper, type: :helper do
  describe "#activity_bubble_radius" do
    it "omits bubbles if there is no activity" do
      expect(helper.activity_bubble_radius(0, 1)).to be_nil
      expect(helper.activity_bubble_radius(0, 0)).to be_nil
    end

    it "scales with the square root of relative activity and bounds the radius" do
      expect(helper.activity_bubble_radius(1, 100_000)).to be_between(29, 30)
      expect(helper.activity_bubble_radius(1, 4)).to eq(38.5)
      expect(helper.activity_bubble_radius(4, 4)).to eq(48)
      expect(helper.activity_bubble_radius(1, 1)).to eq(48)
      expect(helper.activity_bubble_radius(5, 4)).to eq(48)
    end
  end
end
