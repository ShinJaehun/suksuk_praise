# app/services/coupon_templates/weight_balancer.rb
module CouponTemplates
  class WeightBalancer
    TOTAL = 100
    UNIT  = 1

    class TooManyActiveTemplates < StandardError; end

    # === 1) 개인 버킷(현재 사용자) 세트 정규화 ===
    #
    # - 대상: bucket=personal AND created_by_id=user
    # - 규칙:
    #   - inactive는 weight=0으로 보정
    #   - active가 0개면 noop
    #   - active가 1개면 100 몰빵
    #   - active가 여러 개:
    #       * equal: true 또는 전체합이 0이거나 0이 섞여 있으면 균등 분배
    #       * 아니면 기존 비율대로 비례 분배(최소 가중치 1)
    #   - active가 100개를 초과하면 분배하지 않음
    #   - 항상 UNIT(1) 단위로 맞춤
    #
    def self.normalize!(user, equal: false)
      CouponTemplate.transaction do
        all = CouponTemplate.lock
                            .where(created_by_id: user.id, bucket: "personal")
                            .order(:id)
                            .to_a

        actives   = all.select(&:active)
        inactives = all - actives
        if actives.size > TOTAL
          raise TooManyActiveTemplates if equal

          next
        end

        # 개인 세트를 정규화할 때 비활성 쿠폰의 가중치는 0으로 보정한다.
        inactives.each do |tpl|
          w = tpl.weight.to_i
          tpl.update_columns(weight: 0) unless w == 0
        end

        return if actives.empty?
        return actives.first.update_columns(weight: TOTAL) if actives.size == 1

        current = actives.map { _1.weight.to_i }
        sum     = current.sum

        # 명시적 균등 분배 또는 전체합 0/0 포함 → 균등, 그 외 → 비례
        use_equal = equal || sum == 0 || current.any?(&:zero?)

        target =
          if use_equal
            equal_split_units(actives.size, TOTAL, UNIT)
          else
            proportional_split_units(current, TOTAL, UNIT)
          end

        actives.zip(target).each do |tpl, w|
          tpl.update_columns(weight: w) if tpl.weight.to_i != w
        end
      end
    end

    # === 2) 라이브러리(관리자용) 정규화 ===
    #
    # - 대상: bucket=library AND active=true 전체
    # - 의도:
    #   - “기본 추천 세트” 비율을 깔끔하게 관리자가 한 번에 정리
    #   - inactive는 손대지 않음 (히스토리/임시 보관용으로 남길 수 있게)
    #   - active가 1개면 100 몰빵
    #   - active가 여러 개면 UNIT(1) 단위로 균등 분배
    #
    def self.normalize_library!
      CouponTemplate.transaction do
        # 가중치가 0 이하인 활성 라이브러리 쿠폰은 분배 대상에서 제외한다.
        all = CouponTemplate.lock
                            .where(bucket: "library", active: true)
                            .order(:id)
                            .to_a
        bad, actives = all.partition { |tpl| tpl.weight <= 0 }
        raise TooManyActiveTemplates if actives.size > TOTAL

        bad.each do |tpl|
          tpl.update_columns(active: false, weight: 0)
        end

        return if actives.empty?
        return actives.first.update_columns(weight: TOTAL) if actives.size == 1

        target = equal_split_units(actives.size, TOTAL, UNIT)

        actives.zip(target).each do |tpl, w|
          tpl.update_columns(weight: w) if tpl.weight.to_i != w
        end
      end
    end

    # === helpers ===

    # n개 항목을 UNIT 단위로 균등 분배(최대잔여)
    def self.equal_split_units(n, total, unit)
      base      = (total / n / unit) * unit
      remainder = total - base * n

      arr = Array.new(n, base)
      i = 0
      while remainder > 0
        arr[i] += unit
        remainder -= unit
        i = (i + 1) % n
      end
      arr
    end

    # 현재 비중에 비례하여 UNIT 단위로 분배(최대잔여)
    def self.proportional_split_units(weights, total, unit)
      return weights.dup if weights.size * unit > total

      sum = weights.sum
      return equal_split_units(weights.size, total, unit) if sum <= 0

      raw = weights.map { |w| total * (w.to_f / sum) }
      allocated = raw.map { |x| ((x / unit).floor * unit) }
      used = allocated.sum
      left = total - used

      remainders = raw.each_with_index.map { |x, i| [ i, x - allocated[i] ] }
      remainders.sort_by! { |(_i, frac)| -frac }

      idx = 0
      while left > 0
        i, = remainders[idx]
        allocated[i] += unit
        left -= unit
        idx = (idx + 1) % remainders.size
      end

      # 0이 배정된 항목에만 최소 단위를 보장한다. 비례값과 배정값의
      # 차이를 정수로 비교하여 과다 배정된 항목부터 한 단위씩 차감한다.
      allocated.each_index do |i|
        next unless allocated[i].zero?

        donor = allocated.each_index.select { |j| allocated[j] > unit }.max_by do |j|
          [ allocated[j] * sum - total * weights[j], allocated[j], -j ]
        end

        allocated[donor] -= unit
        allocated[i] = unit
      end

      allocated
    end
  end
end
