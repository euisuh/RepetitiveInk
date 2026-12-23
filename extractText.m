function text = extractText(inputPath)
    rows = readLsbRows(inputPath);
    [emptyFrame, marker] = textFrame('');
    overhead = numel(emptyFrame);
    syncLength = numel(marker);
    rowBits = char(double(rows)+'0');
    % Exact repetition takes precedence over valid frames embedded in a payload.
    [text, valid] = exactText(reshape(rowBits.', 1, []), marker, overhead);
    if valid
        return
    end

    lengths = false(1, 255);

    for row = 1:size(rows, 1)
        starts = strfind(rowBits(row, :), marker);
        for start = starts(starts+syncLength+7 <= size(rows, 2))
            count = bin2dec(rowBits(row, start+syncLength:start+syncLength+7));
            if count > 0
                lengths(count) = true;
            end
        end
    end

    for count = find(lengths)
        period = overhead+7*count;
        if period > numel(rows)
            continue
        end
        frame = voteFrame(rows, period, [marker dec2bin(count, 8)], true);
        [text, valid] = decode(frame, syncLength);
        if valid
            return
        end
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
