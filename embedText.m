function processor = embedText(inputPath, text, outputPath)
    if isstring(text) && isscalar(text)
        text = char(text);
    end
    validateattributes(text, {'char'}, {'row', 'nonempty'});
    if numel(text) > 255 || any(double(text) > 127)
        error('RepetitiveInk:InvalidText', 'Text must contain 1 to 255 ASCII characters.');
    end

    frame = textFrame(text);
    processor = WatermarkProcessor(inputPath);
    processor.inject(frame(33:end), frame(1:32));
    processor.saveImage(outputPath, 100);
end
