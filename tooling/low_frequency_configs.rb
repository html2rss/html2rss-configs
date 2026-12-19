# frozen_string_literal: true

##
# Configs whose source publishes rarely by nature. FetchReport never calls
# them stale, and FetchCheck does not read a years-old newest item as a wrong
# year. They are still checked for failures.
module LowFrequencyConfigs
  EXEMPT = {
    'orcid.org/works.yml' => "default record is ORCID's fictional test researcher; works end in 2012",
    'support.apple.com/exchange_repair.yml' => 'Apple adds repair programs rarely'
  }.freeze
end
