function processor = embedText(inputPath, text, outputPath)
    if isstring(text) && isscalar(text)
        text = char(text);
    end
    validateattributes(text, {'char'}, {'row', 'nonempty'});
    if numel(text) > 255 || any(double(text) > 127)
        error('RepetitiveInk:InvalidText', 'Text must contain 1 to 255 ASCII characters.');
    end

    frame = textFrame(text);
    header = frame(1:32);
    if numel(strfind([frame frame(1:31)], header)) ~= 1
        error('RepetitiveInk:MarkerCollision', 'Text frame header repeats within the frame.');
    end
    processor = WatermarkProcessor(inputPath);
    processor.inject(frame, '');
    processor.saveImage(outputPath, 100);
end
