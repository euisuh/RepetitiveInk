function bits = extractWatermark(outputPath, payloadLength, marker)
    validateattributes(payloadLength, {'numeric'}, {'scalar', 'real', 'finite', 'integer', 'positive'});
    validateattributes(marker, {'char'}, {'row', 'nonempty'});
    if any(marker ~= '0' & marker ~= '1')
        error('RepetitiveInk:InvalidBits', 'Marker must contain binary digits.');
    end

    rows = readLsbRows(outputPath);
    if double(payloadLength) > numel(rows)-numel(marker)
        error('RepetitiveInk:NoWatermark', 'Legacy frame is larger than the available image data.');
    end
    [frame, agreement] = voteFrame(rows, double(payloadLength)+numel(marker), marker);
    bits = frame(numel(marker)+1:end);
    repeatedMarkers = strfind([frame frame(1:numel(marker)-1)], marker);
    if agreement < 0.85 || ~isscalar(repeatedMarkers) || repeatedMarkers ~= 1 || all(bits == '?')
        error('RepetitiveInk:NoWatermark', 'No consistent legacy watermark was found.');
    end
end
