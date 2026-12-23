function [frame, agreement] = voteFrame(rows, period, marker, searchAllShifts)
    [height, width] = size(rows);
    exhaustive = nargin == 4 && searchAllShifts;
    columns = 0:width-1;
    if period <= numel(marker) || period > numel(rows)
        error('RepetitiveInk:NoWatermark', 'Frame does not fit the available image data.');
    end
    shift = rowShift(rows, period);
    if ~isempty(shift)
        [frame, agreement] = shiftedVotes(rows, period, marker, shift);
        if agreement > 0 && (~exhaustive || ~any(frame == '?'))
            return
        end
    end

    % shortcut: the sample must contain two observations per bit to infer a
    % shift, increase coverage if narrow crops with sparse observations matter.
    if exhaustive && width < period+15
        sample = rows(1:min(height, max(32, ceil(4*period/width))), :);
        bestAgreement = 0;
        bestShift = [];
        for candidate = 0:period-1
            [sampleFrame, score] = shiftedVotes(sample, period, marker, candidate);
            if score > bestAgreement && ~any(sampleFrame == '?')
                bestAgreement = score;
                bestShift = candidate;
            end
        end
        if ~isempty(bestShift)
            [frame, agreement] = shiftedVotes(rows, period, marker, bestShift);
            if agreement > 0 && ~any(frame == '?')
                return
            end
        end
    end

    % Fall back to rows that identify their own phase unambiguously.
    votes = zeros(period, 2);
    for row = 1:height
        markers = strfind(char(double(rows(row, :))+'0'), marker);
        phases = unique(mod(markers-1, period));
        if isscalar(phases)
            phase = mod(columns-phases, period) + 1;
            votes = votes + accumarray([phase.', double(rows(row, :)).'+1], 1, [period 2]);
        end
    end
    [frame, agreement] = readVotes(votes);
end

function [frame, agreement] = shiftedVotes(rows, period, marker, shift)
    [height, width] = size(rows);
    phase = mod((0:width-1) + (0:height-1).' * shift, period) + 1;
    votes = accumarray([phase(:), double(rows(:))+1], 1, [period 2]);
    [frame, agreement] = readVotes(votes);
    markers = strfind([frame frame(1:numel(marker)-1)], marker);
    if isscalar(markers)
        frame = circshift(frame, 1-markers, 2);
    else
        agreement = 0;
    end
end

function shift = rowShift(rows, period)
    shift = [];
    [height, width] = size(rows);
    if height < 2
        return
    end

    % Sample adjacent rows and require enough overlap to distinguish phases.
    pairs = unique(round(linspace(1, height-1, min(16, height-1))));
    maxOffset = min(period-1, width-16);
    offsets = -maxOffset:maxOffset;
    scores = zeros(size(offsets));
    for k = 1:numel(offsets)
        offset = offsets(k);
        columns = max(1, 1-offset):min(width, width-offset);
        matches = rows(pairs, columns+offset) == rows(pairs+1, columns);
        scores(k) = mean(matches(:));
    end
    best = max(scores);
    if ~isempty(best) && best >= 0.85
        phases = unique(mod(offsets(scores >= best-0.01), period));
        if isscalar(phases)
            shift = phases;
        end
    end
end

function [frame, agreement] = readVotes(votes)
    counts = sum(votes, 2);
    agreement = sum(max(votes, [], 2)) / max(1, sum(counts));
    frame = repmat('?', 1, size(votes, 1));
    frame(counts >= 2 & votes(:, 1) > votes(:, 2)) = '0';
    frame(counts >= 2 & votes(:, 2) > votes(:, 1)) = '1';
end
