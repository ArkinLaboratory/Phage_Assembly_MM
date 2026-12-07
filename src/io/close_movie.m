function close_movie(movie)
%CLOSE_MOVIE Release the file handle opened by open_movie.
movie.reader.close();
end
