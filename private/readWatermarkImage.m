function image = readWatermarkImage(path)
    info = imfinfo(path);
    if max(info(1).Width, info(1).Height) > 1000000 || ...
            double(info(1).Width)*double(info(1).Height) > 32000000
        error('RepetitiveInk:UnsupportedImage', 'Image exceeds the supported dimensions.');
    end
    if any(strcmpi(info(1).Format, {'png', 'ico', 'cur'}))
        if strcmpi(info(1).Format, 'png') && isfield(info, 'Transparency') && ...
                strcmpi(info(1).Transparency, 'simple')
            error('RepetitiveInk:UnsupportedImage', 'Image transparency is unsupported.');
        end
        [image, map, alpha] = imread(path);
        if ~isempty(alpha) && (~isa(alpha, 'uint8') || any(alpha(:) ~= 255))
            error('RepetitiveInk:UnsupportedImage', 'Image transparency is unsupported.');
        end
    else
        [image, map] = imread(path);
    end
    if ~isempty(map)
        error('RepetitiveInk:IndexedImage', 'Convert indexed images to RGB or grayscale first.');
    end
    if ~isa(image, 'uint8') || isempty(image)
        error('RepetitiveInk:UnsupportedImage', 'Use an opaque 8-bit grayscale or RGB image.');
    end
    if ndims(image) > 3 || ~ismember(size(image, 3), [1 3])
        error('RepetitiveInk:UnsupportedImage', 'Use an RGB or grayscale image.');
    end
end
