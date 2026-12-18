require "rails_helper"

RSpec.describe CouponTemplates::WeightBalancer, type: :service do
  describe ".normalize!" do
    it "sets inactive personal template weights to zero" do
      teacher = create(:user, :teacher)
      inactive = create(:coupon_template, created_by: teacher, active: false, weight: 30)
      active = create(:coupon_template, created_by: teacher, active: true, weight: 70)

      described_class.normalize!(teacher)

      expect(inactive.reload.weight).to eq(0)
      expect(active.reload.weight).to eq(100)
    end

    it "assigns all weight to a single active personal template" do
      teacher = create(:user, :teacher)
      template = create(:coupon_template, created_by: teacher, active: true, weight: 10)

      described_class.normalize!(teacher)

      expect(template.reload.weight).to eq(100)
    end

    it "splits weight equally when active templates include zero weight" do
      teacher = create(:user, :teacher)
      first = create(:coupon_template, created_by: teacher, active: true, weight: 0)
      second = create(:coupon_template, created_by: teacher, active: true, weight: 0)
      third = create(:coupon_template, created_by: teacher, active: true, weight: 0)

      described_class.normalize!(teacher)

      weights = [ first.reload.weight, second.reload.weight, third.reload.weight ]

      expect(weights.sum).to eq(100)
      expect(weights).to eq([ 34, 33, 33 ])
      expect(weights.max - weights.min).to eq(1)
    end

    it "preserves proportions using one-point units by default" do
      teacher = create(:user, :teacher)
      first = create(:coupon_template, created_by: teacher, active: true, weight: 7)
      second = create(:coupon_template, created_by: teacher, active: true, weight: 23)

      described_class.normalize!(teacher)

      expect([ first.reload.weight, second.reload.weight ]).to eq([ 23, 77 ])
    end

    it "keeps a minimum weight of one when proportional rounding would assign zero" do
      teacher = create(:user, :teacher)
      templates = [ 1, 100, 100 ].map do |weight|
        create(:coupon_template, created_by: teacher, active: true, weight: weight)
      end

      described_class.normalize!(teacher)

      expect(templates.map { |tpl| tpl.reload.weight }).to eq([ 1, 49, 50 ])
      expect(templates).to all(be_active)
    end

    it "takes a point from the most overallocated template to preserve proportions" do
      teacher = create(:user, :teacher)
      templates = [ 1, 20, 26, 99 ].map do |weight|
        create(:coupon_template, created_by: teacher, active: true, weight: weight)
      end

      described_class.normalize!(teacher)

      expect(templates.map { |tpl| tpl.reload.weight }).to eq([ 1, 13, 18, 68 ])
    end

    it "assigns one to 100 active templates and preserves weights when another is added" do
      teacher = create(:user, :teacher)
      create_list(:coupon_template, 99, created_by: teacher, active: true, weight: 1)
      create(:coupon_template, created_by: teacher, active: true, weight: 100)
      personal = CouponTemplate.personal_for(teacher)

      described_class.normalize!(teacher)

      expect(personal.active.pluck(:weight)).to eq(Array.new(100, 1))

      create(:coupon_template, created_by: teacher, active: true, weight: 100)
      create(:coupon_template, created_by: teacher, active: false, weight: 20)

      expect {
        described_class.normalize!(teacher)
      }.not_to change { personal.order(:id).pluck(:active, :weight) }
    end

    it "does not change another teacher's personal templates" do
      teacher = create(:user, :teacher)
      other_teacher = create(:user, :teacher)
      create(:coupon_template, created_by: teacher, active: true, weight: 10)
      other_template = create(:coupon_template, created_by: other_teacher, active: true, weight: 25)

      described_class.normalize!(teacher)

      expect(other_template.reload.weight).to eq(25)
    end
  end

  describe ".normalize! with equal: true" do
    it "splits three active personal templates equally regardless of their existing weights" do
      teacher = create(:user, :teacher)
      templates = [ 10, 20, 90 ].map do |weight|
        create(:coupon_template, created_by: teacher, weight: weight)
      end
      inactive = create(:coupon_template, created_by: teacher, active: false, weight: 20)
      other = create(:coupon_template, weight: 17)

      described_class.normalize!(teacher, equal: true)

      expect(templates.map { |tpl| tpl.reload.weight }).to eq([ 34, 33, 33 ])
      expect(templates).to all(be_active)
      expect(inactive.reload).to have_attributes(active: false, weight: 0)
      expect(other.reload.weight).to eq(17)
    end

    it "assigns 25 to each of four active personal templates" do
      teacher = create(:user, :teacher)
      templates = [ 5, 10, 20, 90 ].map do |weight|
        create(:coupon_template, created_by: teacher, weight: weight)
      end

      described_class.normalize!(teacher, equal: true)

      expect(templates.map { |tpl| tpl.reload.weight }).to eq([ 25, 25, 25, 25 ])
    end

    it "assigns 100 to a single active personal template" do
      teacher = create(:user, :teacher)
      template = create(:coupon_template, created_by: teacher, weight: 3)

      described_class.normalize!(teacher, equal: true)

      expect(template.reload).to have_attributes(active: true, weight: 100)
    end

    it "leaves an empty active set inactive and resets its weights to zero" do
      teacher = create(:user, :teacher)
      template = create(:coupon_template, created_by: teacher, active: false, weight: 20)

      described_class.normalize!(teacher, equal: true)

      expect(template.reload).to have_attributes(active: false, weight: 0)
    end

    it "rejects more than 100 active personal templates before changing weights" do
      teacher = create(:user, :teacher)
      templates = create_list(:coupon_template, 101, created_by: teacher, weight: 2)

      expect {
        described_class.normalize!(teacher, equal: true)
      }.to raise_error(described_class::TooManyActiveTemplates)

      expect(CouponTemplate.where(id: templates.map(&:id)).pluck(:weight)).to all(eq(2))
    end
  end

  describe ".normalize_library!" do
    it "turns off active library templates with non-positive weight" do
      admin = create(:user, :admin)
      bad = create(:coupon_template, created_by: admin, bucket: "library", active: true, weight: 0)
      good = create(:coupon_template, created_by: admin, bucket: "library", active: true, weight: 100)

      described_class.normalize_library!

      expect(bad.reload).not_to be_active
      expect(bad.weight).to eq(0)
      expect(good.reload.weight).to eq(100)
    end

    it "splits three active library template weights into one-point units totaling 100" do
      admin = create(:user, :admin)
      first = create(:coupon_template, created_by: admin, bucket: "library", active: true, weight: 10)
      second = create(:coupon_template, created_by: admin, bucket: "library", active: true, weight: 20)
      third = create(:coupon_template, created_by: admin, bucket: "library", active: true, weight: 90)
      inactive = create(:coupon_template, created_by: admin, bucket: "library", active: false, weight: 12)

      described_class.normalize_library!

      weights = [ first.reload.weight, second.reload.weight, third.reload.weight ]

      expect(weights.sum).to eq(100)
      expect(weights).to eq([ 34, 33, 33 ])
      expect(inactive.reload).to have_attributes(active: false, weight: 12)
    end

    it "assigns 25 to each of four active library templates" do
      admin = create(:user, :admin)
      templates = [ 5, 10, 20, 90 ].map do |weight|
        create(:coupon_template, created_by: admin, bucket: "library", weight: weight)
      end

      described_class.normalize_library!

      expect(templates.map { |tpl| tpl.reload.weight }).to eq([ 25, 25, 25, 25 ])
    end

    it "leaves an empty active library set unchanged" do
      admin = create(:user, :admin)
      template = create(:coupon_template, created_by: admin, bucket: "library", active: false, weight: 20)

      described_class.normalize_library!

      expect(template.reload).to have_attributes(active: false, weight: 20)
    end

    it "rejects more than 100 positive active library templates before changing weights" do
      admin = create(:user, :admin)
      templates = create_list(:coupon_template, 101, created_by: admin, bucket: "library", weight: 2)
      zero = create(:coupon_template, created_by: admin, bucket: "library", weight: 0)

      expect {
        described_class.normalize_library!
      }.to raise_error(described_class::TooManyActiveTemplates)

      expect(CouponTemplate.where(id: templates.map(&:id)).pluck(:weight)).to all(eq(2))
      expect(zero.reload).to be_active
    end
  end
end
