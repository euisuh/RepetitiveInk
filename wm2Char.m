function watermarkData = wm2Char(extractedWatermark)
    % Reshape the binary data
    binaryData = reshape(extractedWatermark, 7, []).';
    % Convert binary to decimal to character
    watermarkData = char(bin2dec(binaryData)');
    % Remove any trailing null characters (if present)
    watermarkData = strtrim(watermarkData);
end
