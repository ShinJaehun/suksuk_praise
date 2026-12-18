class CouponTemplate < ApplicationRecord
  DEFAULT_IMAGE_KEY = "coupon_templates/default.png".freeze
  ALLOWED_IMAGE_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  MAX_IMAGE_SIZE = 5.megabytes

  has_many :user_coupons, dependent: :restrict_with_exception
  has_one_attached :image

  belongs_to :created_by, class_name: "User"
  belongs_to :source_template, class_name: "CouponTemplate", optional: true

  before_validation :assign_default_image_key, on: :create

  validates :title, presence: true
  validates :weight, presence: true,
                     numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :bucket, presence: true, inclusion: { in: %w[personal library] }
  validates :title, uniqueness: {
    scope: %i[created_by_id bucket],
    case_sensitive: false,
    message: :already_in_bucket
  }
  validate :image_content_type
  validate :image_size

  scope :active, -> { where(active: true) }
  scope :by_bucket, ->(bucket) { where(bucket: bucket) }
  scope :owned_by, ->(user_id) { where(created_by_id: user_id) }
  scope :ordered_by_title, -> { order(:title) }
  scope :personal_for, ->(user) { owned_by(user.id).by_bucket("personal") }

  # 새 교사 계정이 만들어질 때 개인 세트로 복제할 수 있는 라이브러리 쿠폰 목록
  scope :library_onboarding_candidates, lambda {
    joins(:created_by)
      .merge(User.where(role: "admin"))
      .where(bucket: "library", active: true)
  }

  def can_toggle_active?
    active? || weight.to_i.positive?
  end

  private

  def assign_default_image_key
    return if image.attached?
    return if default_image_key.present?
    self.default_image_key = DEFAULT_IMAGE_KEY
  end

  def image_content_type
    return unless image.attached?
    return if ALLOWED_IMAGE_CONTENT_TYPES.include?(image.blob.content_type)

    errors.add(:image, :invalid_content_type)
  end

  def image_size
    return unless image.attached?
    return if image.blob.byte_size <= MAX_IMAGE_SIZE

    errors.add(:image, :too_large)
  end
end
