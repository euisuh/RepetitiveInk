function text = extractText(inputPath)
    rows = readLsbRows(inputPath);
    if all(rows(:) == rows(1))
        error('RepetitiveInk:NoWatermark', 'No complete text frame passed validation.');
    end
    [emptyFrame, marker] = textFrame('');
    overhead = numel(emptyFrame);
    syncLength = numel(marker);
    rowBits = char(rows+uint8('0'));
    % Exact repetition takes precedence over valid frames embedded in a payload.
    [text, valid] = exactText(reshape(rowBits.', 1, []), marker, overhead);
    if valid
        return
    end

    hits = zeros(1, 256);

    for row = 1:size(rows, 1)
        starts = strfind(rowBits(row, :), marker);
        starts = starts(starts+syncLength+7 <= size(rows, 2));
        if ~isempty(starts)
            indices = starts(:) + syncLength + (0:7);
            bits = rowBits(row, :);
            counts = bin2dec(bits(indices));
            hits = hits + accumarray(counts+1, 1, [256 1]).';
        end
    end

    maxCount = min(255, floor((floor(numel(rows)/2)-overhead)/7));
    counts = find(hits(2:maxCount+1));
    [~, order] = sort(hits(counts+1), 'descend');
    counts = counts(order);
    if isempty(counts) && size(rows, 2) < 32
        counts = 1:maxCount;
    end
    bestAgreement = 0;
    % shortcut: finite search can miss a late candidate, raise the budget if recovery requires it.
    budget = 2000000 + 8*numel(rows);
    if ~isempty(counts)
        [offsets, scores] = rowScores(rows, overhead+7*max(counts));
    end
    bestText = '';
    for count = counts
        if budget < numel(rows)
            break
        end
        period = overhead+7*count;
        [frame, agreement, budget] = voteFrame(rows, period, [marker dec2bin(count, 8)], ...
            offsets, scores, budget, @(candidate) validFrame(candidate, syncLength));
        if agreement > bestAgreement
            [text, valid] = decode(frame, syncLength);
            if valid
                bestText = text;
                bestAgreement = agreement;
                if agreement == 1
                    break
                end
            end
        end
    end
    if ~isempty(bestText)
        text = bestText;
        return
    end
    error('RepetitiveInk:NoWatermark', 'No complete text frame passed validation.');
end

function [text, valid] = exactText(stream, marker, overhead)
    text = '';
    valid = false;
    syncLength = numel(marker);
    maxPeriod = overhead + 7*255;
    prefix = stream(1:min(end, 2*maxPeriod));
    starts = strfind(prefix(1:min(end, maxPeriod+syncLength-1)), marker);
    for start = starts
        if start+syncLength+7 > numel(prefix)
            break
        end
        count = bin2dec(prefix(start+syncLength:start+syncLength+7));
        period = overhead+7*count;
        last = start+period-1;
        if count == 0 || start > period || last > numel(prefix)
            continue
        end
        frame = prefix(start:last);
        [text, valid] = decode(frame, syncLength);
        if ~valid || ~isequal(prefix(1:end-period), prefix(period+1:end))
            valid = false;
            continue
        end
        % Two periods at most maxPeriod that agree on this prefix generate
        % the same infinite stream. Only one candidate needs a full check.
        valid = isequal(stream(1:end-period), stream(period+1:end));
        return
    end
end

function [text, valid] = decode(frame, syncLength)
    text = '';
    valid = false;
    if ~any(frame == '?')
        text = wm2Char(frame(syncLength+9:end-8));
        valid = strcmp(frame, textFrame(text));
    end
end

function valid = validFrame(frame, syncLength)
    [~, valid] = decode(frame, syncLength);
end
