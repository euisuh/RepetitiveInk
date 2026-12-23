function bits = extractWatermark(outputPath, payloadLength, marker)
    validateattributes(payloadLength, {'numeric'}, {'scalar', 'integer', 'positive'});
    validateattributes(marker, {'char'}, {'row', 'nonempty'});
    if any(marker ~= '0' & marker ~= '1')
        error('RepetitiveInk:InvalidBits', 'Marker must contain binary digits.');
    end

    [frame, agreement] = voteFrame(readLsbRows(outputPath), payloadLength+numel(marker), marker);
    bits = frame(numel(marker)+1:end);
    repeatedMarkers = strfind([frame frame(1:numel(marker)-1)], marker);
    if agreement < 0.85 || ~isscalar(repeatedMarkers) || repeatedMarkers ~= 1 || all(bits == '?')
        error('RepetitiveInk:NoWatermark', 'No consistent legacy watermark was found.');
    end
end
