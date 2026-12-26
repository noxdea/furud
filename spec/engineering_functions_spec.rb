# frozen_string_literal: true

# The expected values are those of the examples in Microsoft's documentation, unless they are exact or noted.
RSpec.describe "Engineering and security functions" do
  def evaluate(formula)
    cell = Furud::Reference.new(row: 1, column: 1)
    engine = Furud::Engine.new
    engine.set(cell, "=#{formula}")
    value = engine.value(cell)
    value.is_a?(Furud::ErrorValue) ? value.to_s : value
  end

  def self.gives(description, cases)
    it description do
      aggregate_failures do
        cases.each do |formula, expected|
          actual = evaluate(formula)
          matcher = expected.is_a?(Float) ? be_within([expected.abs * 1e-6, 1e-12].max).of(expected) : eq(expected)
          expect(actual).to matcher, "#{formula} gave #{actual.inspect}, expected #{expected.inspect}"
        end
      end
    end
  end

  gives "complex numbers as text",
        "COMPLEX(3,4)" => "3+4i", 'COMPLEX(3,4,"j")' => "3+4j", "COMPLEX(0,1)" => "i", "COMPLEX(0,-1)" => "-i", "COMPLEX(1,0)" => "1", 'COMPLEX(3,4,"k")' => "#VALUE!",
        'IMSUM("3+4i","5-3i")' => "8+i", 'IMSUB("13+4i","5+3i")' => "8+i", 'IMPRODUCT("3+4i","5-3i")' => "27+11i", 'IMDIV("-238+240i","10+24i")' => "5+12i",
        'IMSUM("i","j")' => "#VALUE!", 'IMSUM({"1+i",2;"3i",4})' => "7+4i", 'IMCONJUGATE("3+4i")' => "3-4i", 'IMDIV("1","0")' => "#NUM!"

  gives "parts and functions of complex numbers",
        'IMABS("5+12i")' => 13.0, 'IMREAL("6-9i")' => 6.0, 'IMAGINARY("3+4i")' => 4.0, 'IMAGINARY("-j")' => -1.0, 'IMREAL("1e3-2.5e-1j")' => 1000.0, "IMREAL(4)" => 4.0, 'IMARGUMENT("3+4i")' => 0.92729522,
        'IMARGUMENT("0")' => "#DIV/0!", 'IMABS("3 + i")' => "#NUM!", 'IMABS("34i5")' => "#NUM!", 'IMABS("")' => "#NUM!", "IMABS(TRUE)" => "#VALUE!",
        'IMSQRT("1+i")' => "1.09868411346781+0.455089860562227i", 'IMEXP("1+i")' => "1.46869393991589+2.28735528717884i", 'IMLOG10("3+4i")' => "0.698970004336019+0.402719196273373i",
        'IMCOS("1+i")' => "0.833730025131149-0.988897705762865i", 'IMREAL(IMTAN("4+3i"))' => 0.00490825806749606, 'IMTAN("1+800i")' => "i", 'IMAGINARY(IMPOWER("2+3i",3))' => 9.0,
        'IMLN("0")' => "#NUM!", 'IMCSC("0")' => "#NUM!"

  # The values beyond Microsoft's examples come from mpmath.
  gives "Bessel functions",
        "BESSELI(1.5,1)" => 0.981666428, "BESSELJ(1.9,2)" => 0.329925829, "BESSELK(1.5,1)" => 0.277387804, "BESSELY(2.5,1)" => 0.145918138,
        "BESSELJ(-1.9,1)" => -0.581157072713434, "BESSELJ(22.652169307661516,55)" => 7.157065614441606e-17, "BESSELJ(400,3)" => 0.0096098491409, "BESSELJ(0,0)" => 1.0, "BESSELJ(1,-1)" => "#NUM!", "BESSELY(0,1)" => "#NUM!"

  gives "bonds with coupons",
        "PRICE(DATE(2008,2,15),DATE(2017,11,15),0.0575,0.065,100,2,0)" => 94.63436162, "YIELD(DATE(2008,2,15),DATE(2016,11,15),0.0575,95.04287,100,2,0)" => 0.0650000069,
        "DURATION(DATE(2018,7,1),DATE(2048,1,1),0.08,0.09,2,1)" => 10.9191452816, "MDURATION(DATE(2008,1,1),DATE(2016,1,1),0.08,0.09,2,1)" => 5.73566981,
        "COUPDAYBS(DATE(2011,1,25),DATE(2011,11,15),2,1)" => 71, "COUPDAYS(DATE(2011,1,25),DATE(2011,11,15),2,1)" => 181, "COUPDAYSNC(DATE(2011,1,25),DATE(2011,11,15),2,1)" => 110,
        "COUPNUM(DATE(2007,1,25),DATE(2008,11,15),2,1)" => 4, "COUPNCD(DATE(2011,1,25),DATE(2011,11,15),2,1)" => Date.new(2011, 5, 15), "COUPPCD(DATE(2011,1,25),DATE(2011,11,15),2,1)" => Date.new(2010, 11, 15),
        "COUPPCD(DATE(2024,3,15),DATE(2025,8,31),2)" => Date.new(2024, 2, 29), "PRICE(DATE(2008,2,15),DATE(2008,2,15),0.05,0.05,100,2)" => "#NUM!", "COUPNUM(1,2,3)" => "#NUM!",
        "ODDLPRICE(DATE(2008,2,7),DATE(2008,6,15),DATE(2007,10,15),0.0375,0.0405,100,2,0)" => 99.8782860, "ODDLYIELD(DATE(2008,4,20),DATE(2008,6,15),DATE(2007,12,24),0.0375,99.875,100,2,0)" => 0.0451922,
        "ODDFPRICE(DATE(2008,11,11),DATE(2021,3,1),DATE(2008,10,15),DATE(2009,3,1),0.0785,0.0625,100,2,1)" => 113.597717, "ODDFYIELD(DATE(2008,11,11),DATE(2021,3,1),DATE(2008,10,15),DATE(2009,3,1),0.0575,84.5,100,2,0)" => 0.0772455416,
        "ODDFPRICE(DATE(2008,11,11),DATE(2021,3,1),DATE(2008,10,15),DATE(2009,3,2),0.0785,0.0625,100,2,1)" => "#NUM!",
        "ODDFPRICE(DATE(2010,3,10),DATE(2020,5,15),DATE(2009,3,1),DATE(2010,5,15),0.05,0.04,100,2,1)" => 108.2655845089751, # QuantLib, a long first period
        "ACCRINT(39508,39691,39569,0.1,1000,2,0)" => 16.6666667, "ACCRINT(DATE(2008,3,5),39691,39569,0.1,1000,2,0,FALSE)" => 15.5555556, "ACCRINT(DATE(2008,4,5),39691,39569,0.1,1000,2,0,TRUE)" => 7.22222222

  gives "securities without coupons",
        "INTRATE(DATE(2008,2,15),DATE(2008,5,15),1000000,1014420,2)" => 0.05768, "RECEIVED(DATE(2008,2,15),DATE(2008,5,15),1000000,0.0575,2)" => 1_014_584.65440716, "DISC(0,180,97,100,2)" => 0.06,
        "PRICEDISC(DATE(2008,2,16),DATE(2008,3,1),0.0525,100,2)" => 99.7958333, "YIELDDISC(DATE(2008,2,16),DATE(2008,3,1),99.795,100,2)" => 0.0528225719, "ACCRINTM(39539,39614,0.1,1000,3)" => 20.5479452,
        "PRICEMAT(DATE(2008,2,15),DATE(2008,4,13),DATE(2007,11,11),0.061,0.061,0)" => 99.98449888, "YIELDMAT(DATE(2008,3,15),DATE(2008,11,3),DATE(2007,11,8),0.0625,100.0123,0)" => 0.0609543337,
        "TBILLEQ(DATE(2008,3,31),DATE(2008,6,1),0.0914)" => 0.0941514936, "TBILLPRICE(DATE(2008,3,31),DATE(2008,6,1),0.09)" => 98.45, "TBILLYIELD(DATE(2008,3,31),DATE(2008,6,1),98.45)" => 0.0914169629,
        "TBILLPRICE(DATE(2008,3,31),DATE(2009,6,1),0.09)" => "#NUM!"

  gives "depreciation",
        "VDB(2400,300,3650,0,1)" => 1.31506849, "VDB(2400,300,120,6,18)" => 396.306053, "VDB(2400,300,120,6,18,1.5)" => 311.808937, "VDB(2400,300,10,0,0.875,1.5)" => 315.0, "VDB(2400,300,10,0,10)" => 2100.0,
        "VDB(2400,300,10,3,2)" => "#NUM!", "AMORDEGRC(2400,39679,39813,300,1,0.15,1)" => 776, "AMORLINC(2400,39679,39813,300,1,0.15,1)" => 360.0

  gives "other functions",
        "ACOT(2)" => 0.463647609, "ACOTH(6)" => 0.168236118, "PERCENTOF({1,2},{1,2,3,4})" => 0.3, "PERCENTOF(1,0)" => "#DIV/0!",
        'ARRAYTOTEXT({TRUE,"a";1.5,"b""c"})' => 'TRUE, a, 1.5, b"c', 'ARRAYTOTEXT({TRUE,"a";1.5,"b""c"},1)' => '{TRUE,"a";1.5,"b""c"}', 'VALUETOTEXT("x")' => "x", 'VALUETOTEXT("x",1)' => '"x"', 'VALUETOTEXT("x",2)' => "#VALUE!"
end
